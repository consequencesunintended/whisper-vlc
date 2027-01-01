"""Plays tests/spanish.mkv in an installed VLC and waits for the translation.

    python tests/e2e.py <path to vlc>     (after installing the extension)
"""
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from install import APP  # noqa: E402

OUT = ROOT / "e2e"
OUT.mkdir(exist_ok=True)


def screenshot(name):
    try:
        if sys.platform == "darwin":
            subprocess.run(["screencapture", "-x", OUT / name], timeout=20)
        else:
            from PIL import ImageGrab
            ImageGrab.grab().save(OUT / name)
    except Exception as e:
        print("no screenshot:", e)


def read(name):
    p = APP / name
    return p.read_text("utf-8", "replace") if p.exists() else ""


class MacApp:
    """VLC opened through macOS, as from the Finder. Its window does not come up
    on the build machines when the program inside the app is run directly."""

    def __init__(self, args, logfile):
        app = sys.argv[1].split("/Contents/")[0]
        subprocess.run(["open", "-n", "--stdout", logfile, "--stderr", logfile, "-a", app, "--args", *args], check=True)
        time.sleep(5)

    def poll(self):
        return None if subprocess.run(["pgrep", "-x", "VLC"], stdout=subprocess.DEVNULL).returncode == 0 else "gone"

    def kill(self):
        subprocess.run(["pkill", "-9", "-x", "VLC"])
        time.sleep(2)


def attempt(name, extra, limit, as_app=False):
    """Play the clip on repeat until its translation turns up."""
    for f in ("cues.txt", "state.txt"):
        (APP / f).unlink(missing_ok=True)
    logfile = OUT / f"vlc-{name}.log"
    args = [*extra, "--aout=dummy", "--repeat", "--no-video-title-show", "-vv", str(ROOT / "tests/spanish.mkv")]
    if as_app:
        vlc = MacApp(args, logfile)
    else:
        vlc = subprocess.Popen([sys.argv[1], *args], stdout=open(logfile, "wb"), stderr=subprocess.STDOUT)
    ok, deadline = False, time.time() + limit
    while time.time() < deadline and vlc.poll() is None and not ok:
        time.sleep(1)
        # One is enough: the smallest models do not get every sentence right.
        ok = any(word in read("cues.txt").lower() for word in ("tomato", "madrid", "beach"))
    # Take pictures through one whole loop of the clip.
    for i in range(6 if ok else 1):
        time.sleep(3)
        screenshot(f"{name}-{i}.png")
    print(f"===== {name}: {'ok' if ok else 'NO TRANSLATION'}, VLC exit code {vlc.poll()}")
    vlc.kill()
    log = logfile.read_text("utf-8", "replace").splitlines()
    ours = [x for x in log if "whisper" in x.lower()]
    print("--- state.txt\n" + read("state.txt"))
    print("--- cues.txt\n" + read("cues.txt"))
    print("--- speed.txt\n" + read("speed.txt"))
    print("--- helper.log\n" + read("helper.log")[-6000:])
    print("--- VLC log\n" + "\n".join(ours[-40:] if ok else [x[:300] for x in log[4:60] + ["..."] + log[-90:]]))
    return ok and not any("Error loading script" in x or "whisper_subs:" in x for x in ours)


# The installer tests change this, to see that an update keeps it.
settings = APP / "settings.txt"
settings.write_text(read("settings.txt").replace("lookahead=6", "lookahead=5"), "utf-8")
print("command:", read("command.txt"))
print("settings:", read("settings.txt"))
print("speed, as the installer found it:", read("speed.txt"))
mac = sys.platform == "darwin"
passed = attempt("normal", [] if mac else ["--no-qt-privacy-ask"], 150, as_app=mac)
if not passed:
    # Only to tell a problem with VLC's window from one with the extension.
    attempt("no-interface", ["-I", "dummy"], 90)
    if mac:
        attempt("without-extension", ["--extraintf="], 20, as_app=True)
if "model=" not in read("speed.txt"):
    sys.exit("Nobody found out how fast this computer is")
sys.exit(0 if passed else "FAILED")
