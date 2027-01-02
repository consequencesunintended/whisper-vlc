"""SubAhead helper: started by the VLC loop script, not by hand.

Reads state.txt (what VLC is playing and where), decodes the audio just ahead
of playback, runs it through Whisper (engine/) and appends timed lines to cues.txt.
Everything is local; the only download is the model, the first time it is used.
Exits by itself once VLC stops updating state.txt.
"""
import errno
import logging
import os
import queue
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path
from urllib.parse import urlparse
from urllib.request import url2pathname

import av
import numpy as np

# The models are public. A Hugging Face login saved on this computer is not needed,
# and an expired one would make every download fail.
os.environ["HF_HUB_DISABLE_IMPLICIT_TOKEN"] = "1"
# It would otherwise report usage to its maker. README.md promises not to.
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"

FROZEN = getattr(sys, "frozen", False)  # built by packaging/, not run from source
if FROZEN:
    import install
    DIR = install.APP
    ENGINE = Path(sys._MEIPASS) / "engine"
else:
    DIR = Path(__file__).resolve().parent
    ENGINE = DIR / "engine"
RATE = 16000
if os.name == "nt":
    STORE = Path(os.environ["LOCALAPPDATA"]) / "SubAhead/models"
    OLD_STORE = STORE.parents[1] / "WhisperSubtitles/models"  # up to version 1.9.0
elif sys.platform == "darwin":
    STORE = Path.home() / "Library/Application Support/SubAhead/models"
    OLD_STORE = STORE.parents[1] / "WhisperSubtitles/models"
else:
    STORE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "subahead"
    OLD_STORE = STORE.with_name("whisper-subtitles")
REPO, REVISION = "ggerganov/whisper.cpp", "5359861c739e955e79d9a303bcbc70fb988958b1"
# Compressed versions, which translate as well as the full ones. There is no q8 large-v3.
MODELS = {"tiny": "ggml-tiny-q8_0.bin", "base": "ggml-base-q8_0.bin", "small": "ggml-small-q8_0.bin",
          "medium": "ggml-medium-q8_0.bin", "large-v3": "ggml-large-v3-q5_0.bin"}
MEGABYTES = {"small": 264, "medium": 823, "large-v3": 1081}  # those the Windows installer offers
OLD = "-old"  # marks models of version 1.6 and before, which used another engine
IDLE_EXIT = 60  # seconds without a VLC update (pausing still updates), if it does not say that it closes
log = logging.getLogger("whisper_subs")


def read_state():
    """The current state, or None if missing or caught halfway through a write."""
    try:
        text = (DIR / "state.txt").read_text("utf-8", "replace")
    except OSError:
        return None
    s = dict(line.split("=", 1) for line in text.splitlines() if "=" in line)
    if s.get("end") != "1":
        return None
    try:
        for k in ("beat", "session", "audio"):
            s[k] = int(s[k])
        for k in ("time", "lookahead"):
            s[k] = float(s[k])
    except (KeyError, ValueError):
        return None
    return s


def emit(line):
    with open(DIR / "cues.txt", "a", encoding="utf-8", newline="\n") as f:
        f.write(line + "\n")


def clean(text):
    return " ".join(str(text).split())


def read_pairs(name):
    try:
        text = (DIR / name).read_text("utf-8", "replace")
    except OSError:
        return {}
    return dict(line.split("=", 1) for line in text.splitlines() if "=" in line)


def recommend(name):
    """For the Windows installer and the settings panel."""
    (DIR / "speed.txt").write_text(f"model={name}\nsize={MEGABYTES[name]}\n", "utf-8")


def media_path(uri):
    p = urlparse(uri)
    if p.scheme != "file":
        return uri
    path = url2pathname(p.path)
    if p.netloc and os.name == "nt":
        return f"\\\\{p.netloc}{path}"
    return path


class AudioReader:
    """Sequential 16 kHz mono audio from `start` seconds into a media file."""

    def __init__(self, uri, track, start):
        self.box = av.open(media_path(uri))
        streams = self.box.streams.audio
        if not streams:
            raise ValueError("no audio track")
        self.stream = streams[min(track, len(streams) - 1)]
        self.origin = (self.box.start_time or 0) / av.time_base
        if start > 0:
            self.box.seek(int((start + self.origin) * av.time_base))
        self.resampler = av.AudioResampler("s16", "mono", RATE)
        self.frames = self.box.decode(self.stream)
        self.buf = np.zeros(0, np.float32)
        self.pos = start  # media time of buf[0]
        self.synced = False
        self.eof = False

    def fill(self, seconds):
        need = int(seconds * RATE)
        parts, have = [self.buf], len(self.buf)
        while have < need and not self.eof:
            try:
                frame = next(self.frames)
            except (StopIteration, av.error.EOFError):
                self.eof = True
                break
            except av.error.InvalidDataError:
                continue
            ftime = None if frame.time is None else frame.time - self.origin
            frame.pts = None
            for out in self.resampler.resample(frame):
                pcm = out.to_ndarray().reshape(-1).astype(np.float32) / 32768
                if not self.synced:
                    # Seeks land on or before the target: trim or pad to match.
                    gap = 0 if ftime is None else int((self.pos - ftime) * RATE)
                    if gap >= len(pcm):
                        continue
                    pcm = pcm[gap:] if gap >= 0 else np.concatenate([np.zeros(-gap, np.float32), pcm])
                    self.synced = True
                parts.append(pcm)
                have += len(pcm)
        self.buf = np.concatenate(parts)

    def take(self, seconds):
        """Up to `seconds` of audio, ended at the quietest moment of its second
        half so that words are not cut in two. Returns (start time, samples)."""
        self.fill(seconds)
        n = min(len(self.buf), int(seconds * RATE))
        if not self.eof:
            step = RATE // 50
            lo = n // 2
            energy = np.square(self.buf[lo:n // step * step][: (n - lo) // step * step])
            energy = energy.reshape(-1, step).mean(1)
            smooth = np.convolve(energy, np.ones(10) / 10, "valid")
            # Later cuts win ties, giving Whisper as much context as possible.
            best = len(smooth) - 1 - int(np.argmin(smooth[::-1]))
            n = lo + (best + 5) * step
        start, pcm = self.pos, self.buf[:n]
        self.buf = self.buf[n:]
        self.pos += n / RATE
        return start, pcm

    def close(self):
        self.box.close()


loading = []  # the LoadStatus of each model being fetched
loaded = ""  # name of the model in use


class LoadStatus:
    """Shows on the video how far the model has got, once a second, until closed."""

    STALLED = 15  # seconds without new data before saying so

    def __init__(self, name, session=None):  # without a session it shows nothing
        self.name, self.session = name, session
        self.bars = []
        self.shown = None
        self.best, self.moved = 0, time.monotonic()
        self.stop = threading.Event()
        self.show()
        self.thread = threading.Thread(target=self.loop, daemon=True)

    def __enter__(self):
        from tqdm import tqdm
        bars = self.bars

        class Bar(tqdm):
            """The download library's progress bar: counted, but never drawn."""

            def __init__(self, *args, **kwargs):
                super().__init__(*args, **{**kwargs, "file": open(os.devnull, "w")})
                if kwargs.get("unit") == "B":
                    bars.append(self)

        self.bar = Bar
        self.thread.start()
        loading.append(self)
        return self

    def __exit__(self, *_):
        loading.remove(self)
        self.stop.set()
        self.thread.join()
        if self.session is not None:
            emit(f"M\t{self.session}\t")

    def downloading(self):
        """Whether data is still coming in."""
        return bool(self.best) and time.monotonic() - self.moved < 60

    def progress(self):
        # Bytes received and bytes written are counted apart; show the leader.
        return max(((b.n, b.total or 0) for b in self.bars), default=(0, 0))

    def text(self):
        done, total = self.progress()
        if total < 20e6:  # nothing to download, or the big file has yet to start
            return f"Loading Whisper model '{self.name}'..."
        if done != self.best:
            self.best, self.moved = done, time.monotonic()
        if done >= total:
            return f"Preparing Whisper model '{self.name}'..."
        text = f"Downloading Whisper model '{self.name}': {int(100 * done / total)}% ({done / 1e6:.0f} of {total / 1e6:.0f} MB)"
        if time.monotonic() - self.moved > self.STALLED:
            text += " - no data arriving, check the internet connection"
        return text

    def show(self):
        text = self.text()
        if self.session is None:
            return
        # Skipping around the video starts a new session, which begins blank.
        state = read_state()
        if state:
            self.session = state["session"]
        line = f"M\t{self.session}\t{text}"
        if line != self.shown:
            emit(line)
            self.shown = line

    def loop(self):
        while not self.stop.wait(1):
            self.show()


def move_models():
    """Keeps what earlier versions downloaded."""
    if not OLD_STORE.is_dir() or STORE.exists():
        return
    try:
        STORE.parent.mkdir(parents=True, exist_ok=True)
        OLD_STORE.rename(STORE)
        OLD_STORE.parent.rmdir()  # only if it is empty
    except OSError as e:
        log.info("moving the models: %s", e)


def remove_leftovers():
    """Interrupted downloads cannot be resumed, only waste space."""
    if any(status.session is None for status in loading) or installer_downloads():
        return  # one is still going on
    for f in STORE.glob(".cache/huggingface/download/*.incomplete"):
        try:
            f.unlink()
        except OSError:
            pass


def old_models():
    """What versions up to 1.6 downloaded: {name: its entry in the download library's cache}."""
    from huggingface_hub import scan_cache_dir
    from huggingface_hub.errors import CacheNotFound
    try:
        cache = scan_cache_dir()
    except CacheNotFound:
        return None, {}
    repos = {r.repo_id: r for r in cache.repos if r.repo_type == "model"}
    names = {name + OLD: repos.get(f"Systran/faster-whisper-{name}") for name in MODELS}
    return cache, {name: repo for name, repo in names.items() if repo}


def downloaded():
    """The models on this computer and their sizes."""
    sizes = {name: (STORE / file).stat().st_size for name, file in MODELS.items() if (STORE / file).exists()}
    return {**sizes, **{name: repo.size_on_disk for name, repo in old_models()[1].items()}}


def list_models(error=""):
    """Writes models.txt, from which the settings panel fills its list."""
    lines = [f"{name}={size}\n" for name, size in downloaded().items()]
    (DIR / "models.txt").write_text("".join(lines) + f"error={clean(error)}\n", "utf-8")


def delete_models(*names):
    for name in names:
        if name in MODELS:
            (STORE / MODELS[name]).unlink(missing_ok=True)
    if not any((STORE / file).exists() for file in MODELS.values()) and not loading:
        shutil.rmtree(STORE, ignore_errors=True)
        try:
            STORE.parent.rmdir()  # only if it is empty
        except OSError:
            pass
    # The library must do it: the big files can live outside the model's folder.
    cache, found = old_models()
    revisions = [v.commit_hash for name in names if name in found for v in found[name].revisions]
    if revisions:
        cache.delete_revisions(*revisions).execute()
    left = [name for name in names if name in downloaded()]
    if left:
        raise OSError(f"{', '.join(left)} could not be deleted, a file may be in use")
    log.info("deleted %s", ", ".join(names))


def serve_panel(refresh):
    """Deletes the models the settings panel listed in delete.txt, if any."""
    names, errors = [], []
    if (DIR / "delete.txt").exists():
        # Moved first, so that a name added meanwhile is not lost.
        taken = DIR / "deleting.txt"
        os.replace(DIR / "delete.txt", taken)
        names = taken.read_text("utf-8").split()
        taken.unlink()
    for name in names:
        try:
            if any(status.name == name for status in list(loading)):
                raise OSError(f"{name} is being loaded, try again when that is done")
            if name.removesuffix(OLD) in MODELS:
                delete_models(name)
        except Exception as e:
            log.exception("could not delete %s", name)
            errors.append(str(e))
    if names or refresh:
        try:
            list_models(" ".join(errors))
        except Exception:
            log.exception("could not list the models")


def why(error):
    """What went wrong while loading the model, for the person watching."""
    chain = []
    while error and error not in chain:
        chain.append(error)
        error = error.__cause__ or error.__context__
    for e in chain:
        status = getattr(getattr(e, "response", None), "status_code", None)
        if status:
            return f"huggingface.co answered with error {status}."
        if "CERTIFICATE_VERIFY_FAILED" in str(e):
            return "The secure connection was refused: a VPN, antivirus or wrong clock may be the cause."
        if isinstance(e, OSError) and e.errno == errno.ENOSPC:
            return "The disk is full."
        if isinstance(e, PermissionError):
            return f"No permission to use {e.filename or 'the model folder'}."
    for e in chain:
        if isinstance(e, ConnectionError) or type(e).__name__ in (
                "ConnectError", "ConnectTimeout", "ReadTimeout", "ReadError", "RemoteProtocolError"):
            return "Cannot reach huggingface.co, check the internet connection."
    return " ".join(f"{type(chain[0]).__name__}: {chain[0]}".split())[:150]


class EngineError(Exception):
    pass


engines = []  # those running


def leave():
    for engine in list(engines):
        engine.process.kill()  # holds a lot of memory
    os._exit(0)


class Engine:
    """One run of the program in engine/, which says at its top what to send it."""

    def __init__(self, model, device):
        self.device = device
        self.limit = 30 if device >= 0 else 180  # seconds before an answer counts as stuck
        with open(DIR / "engine.log", "a", encoding="utf-8") as errors:
            self.process = subprocess.Popen(
                [ENGINE_PROGRAM, "run", model, ENGINE / "vad.bin", str(THREADS), str(device)],
                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=errors, **ENGINE_OPTIONS)
        engines.append(self)
        self.lines = queue.Queue()
        threading.Thread(target=self.listen, args=(self.process.stdout,), daemon=True).start()
        self.answer("ready", 180)

    def listen(self, stream):
        for line in stream:
            self.lines.put(line.decode("utf-8", "replace").rstrip("\r\n"))
        self.lines.put(None)

    def answer(self, last, limit):
        end, lines = time.monotonic() + limit, []
        while True:
            try:
                line = self.lines.get(timeout=max(0, end - time.monotonic()))
            except queue.Empty:
                self.close()
                raise EngineError(f"no answer for {limit} s") from None
            if line is None:
                self.close()
                raise EngineError(f"it stopped with code {self.process.returncode}")
            if line == last:
                return lines
            lines.append(line.split("\t"))

    def ask(self, language, task, context, pcm):
        raw = (np.clip(pcm, -1, 1) * 32767).astype("<i2").tobytes()
        try:
            self.process.stdin.write(f"{language} {task} {context} {len(raw) // 2}\n".encode() + raw)
            self.process.stdin.flush()
        except OSError:
            pass  # it stopped, which answer() reports
        return self.answer("E", self.limit)

    def close(self):
        self.process.kill()
        self.process.wait()
        if self in engines:
            engines.remove(self)


ENGINE_PROGRAM = ENGINE / ("whisper-engine.exe" if os.name == "nt" else "whisper-engine")
THREADS = max(1, min(8, (os.cpu_count() or 4) - 1))
# Threads that wait must not keep the processor busy: VLC needs it too, and on a
# busy computer it makes each clip many times slower.
ENGINE_ENV = {**os.environ, "OMP_WAIT_POLICY": "passive"}
if FROZEN and sys.platform == "linux":
    # Points to our own libraries, which can be too old for the graphics drivers.
    ENGINE_ENV.pop("LD_LIBRARY_PATH", None)
ENGINE_OPTIONS = {
    "env": ENGINE_ENV,
    **({"creationflags": subprocess.CREATE_NO_WINDOW} if os.name == "nt" else {}),
}


class Whisper:
    """A loaded model, on whatever runs it best on this computer."""

    COMFORTABLE = 2.5  # seconds for a clip: at least 5 s of speech, and VLC needs time too

    def __init__(self, model):
        self.model = model
        self.engine = None
        self.failed = None  # when the engine last stopped by itself
        (DIR / "engine.log").write_text("")
        self.start(self.graphics() + [-1])

    @staticmethod
    def graphics():
        """Graphics devices worth trying, separate cards before built-in ones."""
        try:
            out = subprocess.run([ENGINE_PROGRAM, "list"], capture_output=True, timeout=60, **ENGINE_OPTIONS)
        except (OSError, subprocess.TimeoutExpired) as e:
            log.warning("could not list the graphics devices: %s", e)
            return []
        found = [line.split("\t") for line in out.stdout.decode("utf-8", "replace").splitlines()]
        log.info("graphics: %s", found or "none")
        return [int(f[0]) for f in sorted(found, key=lambda f: f[1] != "separate")]

    def start(self, devices):
        """Drivers can crash, hang, be slow or give nonsense, so each one first gets
        a clip whose words are known."""
        self.engine = best = None
        clip = np.fromfile(ENGINE / "check.raw", "<i2").astype(np.float32) / 32768
        for device in devices:
            name = "the processor" if device < 0 else f"graphics {device}"
            try:
                engine = Engine(self.model, device)
                if device >= 0:
                    engine.ask("en", "transcribe", "full", clip)  # the first is slow: it prepares the card
                began = time.monotonic()
                text = clean(" ".join(line[-1] for line in engine.ask("en", "transcribe", "full", clip)))
            except EngineError as e:
                log.warning("%s cannot be used: %s", name, e)
                continue
            took = time.monotonic() - began
            log.info("%s: %.2f s for the check, %s", name, took, text)
            if device >= 0 and "country" not in text.lower():
                log.warning("%s gives wrong text", name)
                engine.close()
            elif best and best[0] <= took:
                engine.close()
            else:
                if best:
                    best[1].close()
                best = took, engine
                if took < self.COMFORTABLE:
                    break
        if not best:
            raise EngineError("Whisper does not run on this computer, see engine.log")
        self.engine = best[1]
        self.context = "full" if best[0] < self.COMFORTABLE else "short"
        log.info("using %s, %s context", "the processor" if self.engine.device < 0 else f"graphics {self.engine.device}", self.context)

    def hurry(self):
        self.context = "short"

    def ask(self, language, task, pcm):
        if not self.engine:
            self.start([-1])
        try:
            return self.engine.ask(language, task, self.context, pcm)
        except EngineError as e:
            # Once can be bad luck, or somebody who ended it. Twice is a bad driver.
            again = self.failed is None or time.monotonic() - self.failed > 600
            self.failed = time.monotonic()
            log.warning("the engine failed, starting it again%s: %s", "" if again else " on the processor", e)
            self.start((self.graphics() if again else []) + [-1])
            return self.engine.ask(language, task, self.context, pcm)

    def close(self):
        if self.engine:
            self.engine.close()

    def languages(self, pcm):
        """How likely each language is, or nothing if nobody speaks."""
        for line in self.ask("auto", "-", pcm):
            return {code: float(p) for code, p in (x.split(":") for x in line[1:])}
        return {}

    def transcribe(self, pcm, task, language):
        out = []
        for _, start, end, silent, sure, text in self.ask(language, task, pcm):
            # Whisper can get stuck: "and the car and the car and the car and..."
            text = re.sub(r"(\b.{3,80}?)(?:\W+\1){2,}", r"\1", clean(text))
            if text and not (float(silent) > 0.6 and float(sure) < -0.8):
                out.append((int(start) / 1000, int(end) / 1000, text))
        return out


def measure():
    """Finds the most accurate model that this computer runs with time to spare, and
    notes it in speed.txt. Nothing is downloaded for this: see "time" in engine.cpp."""
    if os.environ.get("SUBAHEAD_TEST_MODEL"):  # for testing the installer without a fast card
        return recommend(os.environ["SUBAHEAD_TEST_MODEL"])
    devices, best = Whisper.graphics() + [-1], "small"
    for name in ("medium", "large-v3"):
        if shutil.disk_usage(Path.home()).free < 3e6 * MEGABYTES[name]:
            break
        for device in devices:
            took = time_model(name, device)
            log.info("%s on %s: %s", name, device, took)
            if took and took < SPARE:
                break
        else:
            break
        best, devices = name, [device]
    recommend(best)


SPARE = 1.5  # seconds for a clip. Less than COMFORTABLE, as this is only an estimate.


def time_model(name, device):
    """Seconds for a clip, or None if it does not run or is far too slow."""
    try:
        out = subprocess.run([ENGINE_PROGRAM, "time", ENGINE / f"{name}.shape", str(THREADS), str(device)],
                             capture_output=True, timeout=8 if device < 0 else 25, **ENGINE_OPTIONS)
        return float(out.stdout)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None


def on_disk(name):
    return (STORE / MODELS[name]).exists()


def installer_downloads():
    """Whether the program started by the Mac or Linux installer is still at it."""
    taken = lock("download.lock")
    if taken:
        taken.close()
    return not taken


def download_after_install():
    """The Mac and Linux installers leave this running, so that the model is there, or on its way,
    when the first video is played."""
    keep = lock("download.lock")  # noqa: F841 - held until exit
    settings = read_pairs("settings.txt")
    name = settings.get("model")
    if not keep or settings.get("enabled") != "1" or name not in MODELS or on_disk(name):
        return
    logging.basicConfig(filename=DIR / "download.log", filemode="w", level=logging.INFO, encoding="utf-8")
    background = Background(get)
    with LoadStatus(name) as status:
        for _ in range(2):  # the second time from the plain servers
            work = threading.Thread(target=background.fetch, args=(name, status))
            work.start()
            while work.is_alive():
                done, total = status.progress()
                (DIR / "download.txt").write_text(f"model={name}\ndone={done}\ntotal={total}\n")
                work.join(1)
            if on_disk(name):
                break
    (DIR / "download.txt").unlink(missing_ok=True)


def download(name, bar):
    if on_disk(name):
        return str(STORE / MODELS[name])
    shown = None
    while installer_downloads():
        now = read_pairs("download.txt")
        if now.get("model") == name:
            shown = bar(unit="B") if shown is None else shown
            shown.n, shown.total = int(now.get("done") or 0), int(now.get("total") or 0)
        elif now:
            break  # another model
        time.sleep(1)
    if on_disk(name):
        return str(STORE / MODELS[name])
    if shown is not None:
        shown.n = shown.total = 0
    remove_leftovers()
    return get(name, bar)


def get(name, bar):
    from huggingface_hub import hf_hub_download
    return hf_hub_download(REPO, MODELS[name], revision=REVISION, local_dir=STORE, tqdm_class=bar)


def load_model(name, bar):
    return Whisper(download(name, bar))


class Background:
    """Downloads a model while another one goes on making subtitles."""

    def __init__(self, how=download):
        self.how = how
        self.thread, self.notices, self.failed = None, [], None

    def want(self, name, used):
        if self.thread and self.thread.is_alive():
            return
        if self.failed is None:
            self.notices.append(f"Downloading Whisper model '{name}'. Until the next video, '{used}' is used.")
        self.thread = threading.Thread(target=self.run, args=(name,), daemon=True)
        self.thread.start()

    def run(self, name):
        with LoadStatus(name) as status:
            self.fetch(name, status)

    def fetch(self, name, status):
        try:
            self.how(name, status.bar)
            self.failed = None
        except Exception as e:
            log.exception("could not download %s, trying again soon", name)
            if self.failed != name:
                self.notices.append(f"Could not download Whisper model '{name}'. {why(e)} Trying again...")
            self.failed = name
            plain_downloads()
            time.sleep(10)


def plain_downloads():
    """Some networks block the faster download servers."""
    from huggingface_hub import constants
    constants.HF_HUB_DISABLE_XET = True


def check_advice(model, name):
    """The estimate can be wrong. Then take it back."""
    if model.context == "full" or name == "small" or read_pairs("speed.txt").get("model") != name:
        return []
    recommend("small")
    return [f"'{name}' turns out to be slow on this computer. To go back to 'small': View > SubAhead"]


class Language:
    """Pools the evidence of several clips: a single 5 s one is easy to misjudge."""

    def __init__(self, source, fixed):
        self.source, self.fixed = source, fixed
        self.scores, self.clips = {}, 0

    def best(self, probs):
        pooled = {lang: self.scores.get(lang, 0) + probs.get(lang, 0) for lang in {*self.scores, *probs}}
        return max(pooled, key=pooled.get)

    def add(self, probs):
        best = self.best(probs)
        for lang, p in probs.items():
            self.scores[lang] = self.scores.get(lang, 0) + p
        self.clips += 1
        if self.clips >= 4 and self.scores[best] > 0.6 * self.clips:
            self.fixed = best
            log.info("language settled: %s", best)


def transcribe(model, pcm, task, language):
    """Returns the language and the timed lines."""
    if language.fixed:
        return language.fixed, model.transcribe(pcm, task, language.fixed)
    probs = model.languages(pcm)
    if not probs:
        return "", []
    best = language.best(probs)
    cues = model.transcribe(pcm, task, best)
    if cues:
        language.add(probs)
    return best, cues


def lock(name):
    """A file only one program can hold, or None; the OS drops the lock if we crash."""
    f = open(DIR / name, "a+")
    try:
        if os.name == "nt":
            import msvcrt
            f.seek(0)
            msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        f.close()
        return None
    return f


def heartbeat():
    """Runs in a thread so that long model downloads do not look like a crash."""
    beat, changed, n, closed = None, time.monotonic(), 0, 0
    listed = None  # the model that was loaded when the list was last written
    me = Path(sys.executable if FROZEN else __file__)
    version = me.stat().st_mtime_ns
    while True:
        if not me.exists() or me.stat().st_mtime_ns != version:
            log.info("updated or uninstalled, exiting")
            leave()
        s = read_state()
        if s and s["beat"] != beat:
            beat, changed = s["beat"], time.monotonic()
        # Closing VLC halfway through a download would waste it: finish first.
        # Twice in a row, as another VLC may still be running and overwrite it.
        closed = closed + 1 if "closed" in read_pairs("state.txt") else 0
        if (closed > 1 or time.monotonic() - changed > IDLE_EXIT) and not any(status.downloading() for status in list(loading)):
            log.info("VLC is gone, exiting")
            leave()
        n += 1
        try:
            (DIR / "alive.txt").write_text(f"{os.getpid()}-{n}")
        except OSError:
            pass
        try:
            serve_panel(listed != loaded)
            listed = loaded
        except OSError:
            log.exception("could not answer the settings panel")
        time.sleep(1)


def run():
    global loaded
    model = model_name = failed = None
    # Left by an earlier VLC. It may be the panel, not a video, that needs us now.
    old = (read_state() or {}).get("beat")
    session = reader = language = None
    background, notices = Background(), []
    while True:
        state = read_state()
        if not state or state["beat"] == old or state["session"] == failed:
            time.sleep(0.1)
            continue
        old = None
        sid = state["session"]
        try:
            wanted = state["model"]
            if wanted != model_name and model and not on_disk(wanted):
                background.want(wanted, model_name)
            elif wanted != model_name and sid != session:
                if model:
                    model.close()
                model = model_name = None
                try:
                    with LoadStatus(wanted, sid) as status:
                        model = load_model(wanted, status.bar)
                except Exception as e:
                    log.exception("could not load the model, trying again soon")
                    emit(f"M\t{status.session}\tCould not load Whisper model '{wanted}'. {why(e)} Trying again...")
                    plain_downloads()
                    time.sleep(10)
                    continue
                loaded = model_name = wanted
                notices += check_advice(model, wanted)
                continue  # playback moved on while loading
            if sid != session:
                if reader:
                    reader.close()
                    reader = None
                source = (state["uri"], state["audio"], state["language"])
                if not language or language.source != source:
                    language = Language(source, None if state["language"] == "auto" else state["language"])
                reader = AudioReader(state["uri"], state["audio"], state["time"])
                session = sid
                emit(f"M\t{sid}\t")
                emit(f"B\t{sid}\t{int(state['time'] * 1000)}")
            while background.notices:
                notices.append(background.notices.pop(0))
            if notices:
                emit(f"H\t{sid}\t{' '.join(notices)}")
                notices.clear()
            if reader.eof and not len(reader.buf):
                time.sleep(0.2)
                continue
            if reader.pos < state["time"] - 2:
                # Too slow to keep up: skip to now rather than caption the past.
                log.warning("%.1f s behind, skipping ahead", state["time"] - reader.pos)
                emit(f"S\t{sid}")
                model.hurry()
                reader.close()
                reader = AudioReader(state["uri"], state["audio"], state["time"])
            if reader.pos >= state["time"] + state["lookahead"]:
                time.sleep(0.1)
                continue
            start, pcm = reader.take(max(5.0, state["lookahead"]))
            began = time.monotonic()
            spoken, cues = transcribe(model, pcm, state["task"], language)
            log.info("%.1f-%.1f s (playing %.1f) took %.1f s, %s: %s", start, reader.pos,
                     state["time"], time.monotonic() - began, spoken or "no speech", cues)
            for i, (a, b, text) in enumerate(cues):
                # Hold short lines long enough to read, but not over the next one.
                b = max(b, a + min(4.0, 1.0 + len(text) / 20))
                if i + 1 < len(cues):
                    b = min(b, max(cues[i + 1][0], a + 0.1))
                emit(f"C\t{sid}\t{int((start + a) * 1000)}\t{int((start + b) * 1000)}\t{text}")
            emit(f"R\t{sid}")
        except Exception as e:
            log.exception("failed")
            emit(f"M\t{sid}\tSubAhead: {clean(e)[:120]}")
            failed = sid


def main():
    # Without a console these are None, and the download progress bar crashes.
    sys.stdout = sys.stdout or open(os.devnull, "w")
    sys.stderr = sys.stderr or open(os.devnull, "w")
    if FROZEN and len(sys.argv) > 1:
        if sys.argv[1] == "--use-model":  # chosen in the Windows installer
            return install.set_model(sys.argv[2])
        move_models()
        if sys.argv[1] == "--download":
            return download_after_install()
        if sys.argv[1] == "--delete-models":
            return delete_models(*MODELS, *(name + OLD for name in MODELS))
        install.packaged(sys.argv[1])
        if sys.argv[1] == "--install":
            list_models()
            if os.name == "nt":  # other installers cannot ask anything afterwards
                measure()
        return
    if hasattr(signal, "pthread_sigmask"):
        # VLC starts us with signals blocked, which would make `kill` do nothing.
        signal.pthread_sigmask(signal.SIG_SETMASK, [])
    keep = lock("lock")  # held until exit: one helper at a time
    if not keep:
        return
    logging.basicConfig(filename=DIR / "helper.log", filemode="w", level=logging.INFO,
                        encoding="utf-8", format="%(asctime)s %(message)s")
    logging.getLogger("httpx").setLevel(logging.WARNING)
    (DIR / "cues.txt").write_text("")
    move_models()
    threading.Thread(target=heartbeat, daemon=True).start()
    run()


if __name__ == "__main__":
    main()
