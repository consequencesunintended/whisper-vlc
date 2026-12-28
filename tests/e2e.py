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


print("command:", read("command.txt"))
args = [sys.argv[1], "--no-qt-privacy-ask"] if sys.platform != "darwin" else [sys.argv[1]]
vlc = subprocess.Popen(args + ["--aout=dummy", "--repeat", "--no-video-title-show", "-vv", str(ROOT / "tests/spanish.mkv")],
                       stdout=open(OUT / "vlc.log", "wb"), stderr=subprocess.STDOUT)
ok, deadline = False, time.time() + 420
while time.time() < deadline and vlc.poll() is None and not ok:
    time.sleep(1)
    ok = "tomato" in read("cues.txt").lower()
if ok:
    # Take pictures through one whole loop of the clip.
    for i in range(6):
        time.sleep(3)
        screenshot(f"{i}.png")
print("VLC exit code:", vlc.poll())
vlc.kill()
print("--- cues.txt\n" + read("cues.txt"))
print("--- helper.log\n" + read("helper.log")[-6000:])
log = (OUT / "vlc.log").read_text("utf-8", "replace")
lines = [x for x in log.splitlines() if "whisper" in x.lower()]
print("--- VLC log\n" + "\n".join(lines[-40:]))
bad = [x for x in lines if "Error loading script" in x or "whisper_subs:" in x]
sys.exit(0 if ok and not bad else "FAILED")
