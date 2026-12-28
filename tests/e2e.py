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


def attempt(name, extra, limit):
    """Play the clip on repeat until its translation turns up."""
    for f in ("cues.txt", "state.txt"):
        (APP / f).unlink(missing_ok=True)
    logfile = OUT / f"vlc-{name}.log"
    vlc = subprocess.Popen(
        [sys.argv[1], *extra, "--aout=dummy", "--repeat", "--no-video-title-show", "-vv", str(ROOT / "tests/spanish.mkv")],
        stdout=open(logfile, "wb"), stderr=subprocess.STDOUT)
    ok, deadline = False, time.time() + limit
    while time.time() < deadline and vlc.poll() is None and not ok:
        time.sleep(1)
        ok = "madrid" in read("cues.txt").lower()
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
    print("--- helper.log\n" + read("helper.log")[-6000:])
    print("--- VLC log\n" + "\n".join(ours[-40:] if ok else [x[:300] for x in log[4:200] + log[-60:]]))
    return ok and not any("Error loading script" in x or "whisper_subs:" in x for x in ours)


print("command:", read("command.txt"))
print("settings:", read("settings.txt"))
mac = sys.platform == "darwin"
passed = attempt("normal", [] if mac else ["--no-qt-privacy-ask"], 240)
if not passed:
    # Only to tell a problem with VLC's window from one with the extension.
    attempt("no-interface", ["-I", "dummy"], 90)
sys.exit(0 if passed else "FAILED")
