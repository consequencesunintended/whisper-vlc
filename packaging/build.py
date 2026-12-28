"""Bundles the helper, Python and Whisper into dist/whisper-subs/."""
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sep = os.pathsep
subprocess.run([
    sys.executable, "-m", "PyInstaller", "--noconfirm", "--clean", "--onedir",
    "--name", "whisper-subs", "--paths", str(ROOT),
    "--add-data", f"{ROOT / 'lua'}{sep}lua",
    "--collect-all", "faster_whisper", "--collect-all", "ctranslate2",
    "--collect-all", "av", "--collect-all", "onnxruntime",
    # Optional for PyAV and only used for still images.
    "--exclude-module", "PIL",
    *(["--noconsole"] if os.name == "nt" else []),
    str(ROOT / "helper.py"),
], check=True, cwd=ROOT)
