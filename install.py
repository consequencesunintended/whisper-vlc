#!/usr/bin/env python3
"""Installs SubAhead for the current user. Close VLC first.

    python install.py              install or update
    python install.py --uninstall  remove
"""
import os
import platform
import re
import shutil
import subprocess
import sys
import time
import venv
from pathlib import Path

HERE = Path(getattr(sys, "_MEIPASS", None) or Path(__file__).resolve().parent)
HOME = Path.home()
if os.name == "nt":
    DATA = Path(os.environ["APPDATA"]) / "vlc"
    VLCRC = DATA / "vlcrc"
elif sys.platform == "darwin":
    DATA = HOME / "Library/Application Support/org.videolan.vlc"
    VLCRC = HOME / "Library/Preferences/org.videolan.vlc/vlcrc"
else:
    DATA = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share") / "vlc"
    VLCRC = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config") / "vlc/vlcrc"

APP = DATA / "whisper_subs"
SCRIPTS = ["lua/extensions/whisper_subs.lua", "lua/intf/whisper_subs_loop.lua"]
LOOP = "whisper_subs_loop"


def get(text, key):
    m = re.search(rf"^{key}=(.*)$", text, re.M)
    return m.group(1).strip() if m else ""


def put(text, section, key, value):
    line = f"{key}={value}" if value else f"#{key}="
    pattern = re.compile(rf"^#?{key}=.*$", re.M)
    if pattern.search(text):
        return pattern.sub(lambda _: line, text, count=1)
    if not value:
        return text
    header = re.compile(rf"^\[{section}\].*$", re.M)
    if header.search(text):
        return header.sub(lambda m: f"{m.group(0)}\n{line}", text, count=1)
    return f"{text.rstrip()}\n\n[{section}]\n{line}\n".lstrip()


def configure(on):
    """Tell VLC to run (or stop running) the loop script at startup."""
    text = VLCRC.read_text("utf-8") if VLCRC.exists() else ""
    if not text and not on:
        return
    current = get(text, "lua-intf")
    if on and current not in ("", "dummy", LOOP):
        sys.exit(f"VLC already runs another Lua interface script ('{current}') and only "
                 f"supports one. Clear lua-intf in {VLCRC} and run this again.")
    extra = [x for x in get(text, "extraintf").split(":") if x]
    if on:
        extra += [] if "luaintf" in extra else ["luaintf"]
    elif current == LOOP:
        extra = [x for x in extra if x != "luaintf"]
    else:
        return
    if VLCRC.exists():
        shutil.copy2(VLCRC, VLCRC.with_name("vlcrc.before-whisper-subs"))
    text = put(text, "core", "extraintf", ":".join(extra))
    text = put(text, "lua", "lua-intf", LOOP if on else "")
    VLCRC.parent.mkdir(parents=True, exist_ok=True)
    VLCRC.write_text(text, "utf-8")


def portable(path):
    """VLC on Windows cannot run a command holding characters outside the
    system code page (say, an accented user name), so let cmd fill those in."""
    for var in ("LOCALAPPDATA", "APPDATA") if os.name == "nt" else ():
        base = os.environ.get(var)
        if base and str(path).lower().startswith(base.lower() + "\\"):
            return f"%{var}%" + str(path)[len(base):]
    return str(path)


def register(*command):
    """Add the scripts to VLC and tell them how to start the helper."""
    configure(True)
    for s in SCRIPTS:
        (DATA / s).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(HERE / s, DATA / s)
    APP.mkdir(parents=True, exist_ok=True)
    (APP / "command.txt").write_text("\n".join(map(portable, command)) + "\n", "utf-8")
    settings = APP / "settings.txt"
    if not settings.exists():
        # Intel Macs are 2020 or older, and "small" is too slow for many of them.
        old_mac = sys.platform == "darwin" and platform.machine() == "x86_64"
        settings.write_text(f"enabled=1\nmodel={'base' if old_mac else 'small'}\ntask=translate\nlanguage=auto\nlookahead=10\n")
        return
    # Up to version 1.9 it was 5, which translates worse. "wait" means that the viewer
    # has saved the settings, so the number may be a choice.
    text = settings.read_text("utf-8")
    if "wait=" not in text:
        settings.write_text(re.sub(r"(?m)^lookahead=5$", "lookahead=10", text), "utf-8")


def set_model(name):
    settings = APP / "settings.txt"
    settings.write_text(re.sub(r"(?m)^model=.*$", f"model={name}", settings.read_text("utf-8")), "utf-8")


def install():
    APP.mkdir(parents=True, exist_ok=True)
    shutil.copy2(HERE / "helper.py", APP / "helper.py")
    time.sleep(2)  # a helper still running sees the new file and exits
    print("Installing Python libraries...", flush=True)
    venv.create(APP / "venv", with_pip=True)
    bindir = APP / "venv" / ("Scripts" if os.name == "nt" else "bin")
    python = bindir / ("python.exe" if os.name == "nt" else "python")
    subprocess.run([python, "-m", "pip", "install", "-q", "-U", "av", "numpy", "huggingface-hub"], check=True)
    print("Building the engine (needs git, CMake, a C++ compiler and the Vulkan SDK)...", flush=True)
    subprocess.run([sys.executable, HERE / "engine/build.py", APP / "engine"], check=True)
    # pythonw has no console window
    run_with = bindir / "pythonw.exe" if os.name == "nt" else python
    register(run_with, APP / "helper.py")
    print("Done. Start VLC and play something. Settings: View > SubAhead"
          " (on macOS: VLC > Extensions).")


def uninstall():
    configure(False)
    for s in SCRIPTS:
        (DATA / s).unlink(missing_ok=True)
    (APP / "helper.py").unlink(missing_ok=True)
    time.sleep(2)  # a helper still running notices and exits
    shutil.rmtree(APP, ignore_errors=True)
    if APP.exists():
        print(f"Some files are still in use. Close VLC and delete {APP}")
    print("Removed. Downloaded models stay, unless they were deleted in the settings panel.")


def packaged(action):
    """Called by the installers, which carry their own Python."""
    try:
        if action == "--install":
            register(sys.executable)
        elif action == "--uninstall":
            uninstall()
        else:
            sys.exit(f"Unknown option {action}")
    except SystemExit as e:
        if os.name == "nt" and isinstance(e.code, str):
            import ctypes
            ctypes.windll.user32.MessageBoxW(None, e.code, "SubAhead", 0x10)
        raise


if __name__ == "__main__":
    if sys.version_info < (3, 9):
        sys.exit("Python 3.9 or newer is needed.")
    uninstall() if "--uninstall" in sys.argv else install()
