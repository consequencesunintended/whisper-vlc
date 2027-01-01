"""Bundles the helper, Python and the engine in build/engine into dist/whisper-subs/."""
import os
import re
import shutil
import subprocess
import sys
import sysconfig
from importlib import metadata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sep = os.pathsep
subprocess.run([
    sys.executable, "-m", "PyInstaller", "--noconfirm", "--clean", "--onedir",
    "--workpath", str(ROOT / "build/pyinstaller"),
    "--name", "whisper-subs", "--paths", str(ROOT),
    "--add-data", f"{ROOT / 'lua'}{sep}lua",
    "--add-data", f"{ROOT / 'build/engine'}{sep}engine",
    "--collect-all", "av",
    # Optional for PyAV and only used for still images.
    "--exclude-module", "PIL",
    *(["--noconsole"] if os.name == "nt" else []),
    # Its library is under the GPL, and nothing here needs it.
    *(["--exclude-module", "readline"] if sys.platform == "linux" else []),
    str(ROOT / "helper.py"),
], check=True, cwd=ROOT)

# License texts of everything bundled. THIRD_PARTY_LICENSES.md says what is what.
out = ROOT / "dist/whisper-subs/licenses"
shutil.copytree(ROOT / "packaging/licenses", out)
for f in ("LICENSE", "THIRD_PARTY_LICENSES.md"):
    shutil.copy(ROOT / f, out)
shutil.copy(ROOT / "build/engine/LICENSE.txt", out / "whisper.cpp.txt")
python = [Path(sys.base_prefix) / "LICENSE.txt", Path(sysconfig.get_path("stdlib")) / "LICENSE.txt"]
shutil.copy(next(f for f in python if f.exists()), out / "python.txt")
if sys.platform == "linux":
    inside = ROOT / "dist/whisper-subs/_internal"
    # The engine's libraries are in engine/. The rest must be those of the computer
    # it runs on: graphics drivers and the C library do not work with older ones.
    for f in inside.iterdir():
        if re.match(r"lib(whisper|ggml.*|vulkan|gomp|mvec|stdc\+\+|gcc_s)\.so", f.name):
            f.unlink()
    for f in inside.glob("lib*.so*"):
        if f.is_symlink() or f.name.startswith("libpy"):
            continue
        # From the system this is built on, whose packages carry their licenses.
        found = subprocess.run(["dpkg", "-S", f"*/{f.name}"], capture_output=True, text=True).stdout
        package = found.split(":")[0]
        if not package:
            sys.exit(f"No license text for {f.name}")
        (out / "system").mkdir(exist_ok=True)
        shutil.copy(f"/usr/share/doc/{package}/copyright", out / "system" / f"{package}.txt")
missing = []
for name in re.findall(r"^([\w.-]+)==", (ROOT / "packaging/requirements.txt").read_text(), re.M):
    try:
        dist = metadata.distribution(name)
    except metadata.PackageNotFoundError:
        continue  # for another platform
    texts = [f for f in dist.files if f.suffix != ".py"
             and re.search("licen[cs]e|copying|notice", f.name, re.I)]
    for f in texts:
        to = out / "python-packages" / name / "_".join(p for p in f.parts if p != "..")
        to.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(dist.locate_file(f), to)
    if not texts and not (out / f"{name}.txt").exists():
        missing.append(name)
if missing:
    sys.exit(f"No license text for {missing}: add it to packaging/licenses/")
