"""Compares today's Whisper engine with whisper.cpp on this computer.

Nothing is installed or changed, and nothing is sent anywhere. The models are
downloaded into this folder (or reused if the VLC extension already has one).
"""
import multiprocessing
import os
import platform
import queue
import re
import statistics
import subprocess
import sys
import threading
import time
from pathlib import Path

os.environ.update(HF_HUB_DISABLE_IMPLICIT_TOKEN="1", HF_HUB_DISABLE_TELEMETRY="1", HF_HUB_DISABLE_XET="1",
                  ORT_DISABLE_TELEMETRY="1", HF_HUB_DISABLE_SYMLINKS_WARNING="1")

FOLDER = Path(sys.executable if getattr(sys, "frozen", False) else __file__).resolve().parent
DATA = Path(getattr(sys, "_MEIPASS", FOLDER))
MODELS = FOLDER / "models"
ENGINE = DATA / "engine" / ("engine.exe" if os.name == "nt" else "engine")
CORES = os.cpu_count() or 4
THREADS = max(1, min(8, CORES - 1))  # what the extension uses
LIMIT = 90  # seconds for one step before giving up on it
CLIPS = [line.split("\t") for line in (DATA / "clips/clips.tsv").read_text("utf-8").splitlines()]
ROUNDS = 2
HIDE = {"creationflags": subprocess.CREATE_NO_WINDOW} if os.name == "nt" else {}
report = []


def say(text=""):
    print(text, flush=True)
    report.append(text)
    (FOLDER / "results.txt").write_text("\n".join(report) + "\n", "utf-8")


def processor():
    try:
        if sys.platform == "darwin":
            return subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip()
        if os.name == "nt":
            import winreg
            with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DESCRIPTION\System\CentralProcessor\0") as k:
                return winreg.QueryValueEx(k, "ProcessorNameString")[0].strip()
    except Exception:
        pass
    return platform.machine()


def download():
    from huggingface_hub import hf_hub_download, snapshot_download
    print("Getting the models (up to 750 MB the first time)...", flush=True)
    try:
        current = snapshot_download("Systran/faster-whisper-small", local_files_only=True)
        if not (Path(current) / "model.bin").exists():
            raise FileNotFoundError
    except Exception:
        current = snapshot_download("Systran/faster-whisper-small", local_dir=MODELS / "current",
                                    allow_patterns=["*.json", "*.txt", "model.bin"])
    new = hf_hub_download("ggerganov/whisper.cpp", "ggml-small-q8_0.bin", local_dir=MODELS)
    vad = hf_hub_download("ggml-org/whisper-vad", "ggml-silero-v6.2.0.bin", local_dir=MODELS)
    return current, new, vad


def current_engine(folder, device):
    """Runs in its own process, so that a crash does not end the test."""
    import numpy as np
    import onnxruntime
    onnxruntime.disable_telemetry_events()
    from faster_whisper import WhisperModel
    sys.stdout.reconfigure(encoding="utf-8")
    t = time.perf_counter()
    model = WhisperModel(folder, device=device, compute_type="int8" if device == "cpu" else "auto",
                         cpu_threads=THREADS)
    print(f"{time.perf_counter() - t:.3f}\tloaded", flush=True)
    for line in sys.stdin:
        lang, path = line.split()
        pcm = np.fromfile(path, np.int16).astype(np.float32) / 32768
        t = time.perf_counter()
        segments, _ = model.transcribe(
            pcm, task="translate", language=lang, beam_size=2, vad_filter=True,
            vad_parameters={"min_silence_duration_ms": 500}, temperature=(0.0, 0.4),
            condition_on_previous_text=False, no_speech_threshold=0.6)
        text = "".join(s.text for s in segments)
        print(f"{time.perf_counter() - t:.3f}\t{text}", flush=True)
    os._exit(0)


def measure(name, command, passive=False):
    print(f"Testing: {name}...", flush=True)
    env = dict(os.environ, **({"OMP_WAIT_POLICY": "passive"} if passive else {}))
    with open(FOLDER / "errors.txt", "w+b") as errors:
        p = subprocess.Popen(command, cwd=DATA / "clips", env=env, stdin=subprocess.PIPE,
                             stdout=subprocess.PIPE, stderr=errors, **HIDE)
        answers = queue.Queue()
        threading.Thread(target=lambda: ([answers.put(x) for x in p.stdout], answers.put(None)),
                         daemon=True).start()
        lines, notes, end, problem = [], set(), time.monotonic() + LIMIT, ""
        todo = "".join(f"{lang} {file}\n" for _ in range(ROUNDS) for lang, file, _ in CLIPS)
        try:
            p.stdin.write(todo.encode())
            p.stdin.close()
        except OSError:
            pass  # it stopped early; its exit code is reported below
        while True:
            try:
                line = answers.get(timeout=max(0.1, end - time.monotonic()))
            except queue.Empty:
                problem = f"stopped after {LIMIT} s"
                p.kill()
                break
            if line is None:
                if p.wait():
                    problem = f"failed (code {p.returncode})"
                break
            line = line.decode("utf-8", "replace").rstrip("\r\n")
            took = re.match(r"(\d+\.\d+)\t(.*)", line)
            if took:
                lines.append((float(took[1]), took[2].strip()))
            elif line.strip():  # a library's own message
                notes.add(line.strip().replace(str(Path.home()), "~")[:200])
        p.wait()
        errors.seek(0)
        said = errors.read().decode("utf-8", "replace").strip().splitlines()
    times = [t for t, _ in lines[1:]]
    result = "no result"
    if times:
        # The first clip is slower on graphics cards: they prepare their programs then.
        rest = times[1:] or times
        result = f"{statistics.median(rest):6.2f} s   slowest {max(rest):6.2f} s   first {times[0]:6.2f} s   loading {lines[0][0]:5.1f} s"
    say(f"{name:44}{result}{'   ' + problem if problem else ''}")
    for note in sorted(notes)[:3]:
        say(f"    (it said: {note})")
    if problem and said:
        # Only the message: it could otherwise name folders on this computer.
        say("    " + said[-1].replace(str(Path.home()), "~")[:200])
    return [text for _, text in lines[1:len(CLIPS) + 1]]


def main():
    say("Whisper engine test 1")
    say(f"{platform.system()} {platform.release()} {platform.machine()}, {processor()}, {CORES} threads (using {THREADS})")
    current, new, vad = download()
    me = [sys.executable] if getattr(sys, "frozen", False) else [sys.executable, __file__]
    listed = subprocess.run([ENGINE, "list"], capture_output=True, timeout=LIMIT, **HIDE)
    cards = [x.split("\t") for x in listed.stdout.decode("utf-8", "replace").splitlines()]
    for number, name, description in cards:
        say(f"Graphics {number}: {description} ({name})")
    if not cards:
        say("Graphics: none that whisper.cpp can use")

    def ours(device):
        return [*me, "--current", current, device]

    def cpp(context, gpu):
        return [ENGINE, "run", new, vad, str(THREADS), str(context), str(gpu)]

    say("\nTime per 5-second clip (lower is better)")
    texts = {}

    def test(name, command, **more):
        texts[name] = measure(name, command, **more)

    test("Current engine, processor", ours("cpu"))
    import ctranslate2
    if ctranslate2.get_cuda_device_count():
        test("Current engine, NVIDIA graphics", ours("cuda"))
    if getattr(ctranslate2, "get_mps_device_count", lambda: 0)():
        test("Current engine, Apple graphics", ours("mps"))
    test("whisper.cpp, processor", cpp(512, -1), passive=True)
    for number, _, _ in cards[:3]:
        test(f"whisper.cpp, graphics {number}", cpp(0, number))
        test(f"whisper.cpp, graphics {number}, short clips", cpp(512, number))

    say(f"\nWith {max(1, CORES // 2)} threads kept busy by something else")
    busy = subprocess.Popen([ENGINE, "burn", str(max(1, CORES // 2))], stdin=subprocess.PIPE, **HIDE)
    try:
        test("Busy: current engine, processor", ours("cpu"))
        test("Busy: whisper.cpp, processor", cpp(512, -1), passive=True)
        test("Busy: whisper.cpp, processor, no setting", cpp(512, -1))
        if cards:
            test("Busy: whisper.cpp, graphics 0, short clips", cpp(512, 0), passive=True)
    finally:
        busy.kill()

    say("\nTranslations")
    for i, (_, _, reference) in enumerate(CLIPS):
        say(f"\n{i + 1}. Should be: {reference}")
        for name, lines in texts.items():
            if not name.startswith("Busy"):
                say(f"   {name}: {lines[i] if i < len(lines) else '-'}")
    (FOLDER / "errors.txt").unlink(missing_ok=True)


if __name__ == "__main__":
    multiprocessing.freeze_support()  # else Python's own helper process repeats the whole test
    if sys.argv[1:2] == ["--current"]:
        current_engine(*sys.argv[2:4])
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8", errors="replace")
    code = 0
    try:
        main()
        print("\nDone. The same text is in results.txt, next to this program.")
    except KeyboardInterrupt:
        code = 1
    except Exception as e:
        say(f"The test stopped: {type(e).__name__}: {str(e).replace(str(Path.home()), '~')[:300]}")
        code = 1
    if "--no-wait" not in sys.argv:
        input("Press Enter to close.")
    sys.exit(code)
