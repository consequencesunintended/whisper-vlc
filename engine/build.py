#!/usr/bin/env python3
"""Builds the Whisper engine: python engine/build.py <folder to put it in>

Needs git, CMake and a C++ compiler, and on Windows and Linux also the Vulkan SDK
(without it, on Linux, the engine only uses the processor).
"""
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
COMMIT = "96ec4d9823e9d0211944172da35f9f29134af990"  # v1.9.6


def run(*command, **more):
    subprocess.run([str(c) for c in command], check=True, **more)


def build(target, work):
    source, out = work / "whisper.cpp", work / "out"
    if not (source / ".git").exists():
        run("git", "init", "-q", source)
    run("git", "fetch", "-q", "--depth", "1", "https://github.com/ggml-org/whisper.cpp", COMMIT, cwd=source)
    run("git", "-c", "advice.detachedHead=false", "checkout", "-q", "-f", COMMIT, cwd=source)
    # One processor part per generation of chips, chosen when it starts, so that the
    # same program is quick on new computers and still runs on old ones.
    options = ["-DCMAKE_BUILD_TYPE=Release", "-DBUILD_SHARED_LIBS=ON", "-DGGML_NATIVE=OFF",
               "-DGGML_BACKEND_DL=ON", "-DGGML_CPU_ALL_VARIANTS=ON"]
    if sys.platform == "darwin":
        apple = platform.machine() == "arm64"
        # The graphics chips of Intel Macs are not worth the trouble.
        options += [f"-DCMAKE_OSX_DEPLOYMENT_TARGET={'14.0' if apple else '12.0'}", "-DGGML_OPENMP=OFF",
                    f"-DGGML_METAL={'ON' if apple else 'OFF'}", "-DGGML_METAL_EMBED_LIBRARY=ON",
                    "-DCMAKE_BUILD_WITH_INSTALL_RPATH=ON", "-DCMAKE_INSTALL_RPATH=@loader_path"]
    else:
        vulkan = os.name == "nt" or shutil.which("glslc")
        options += [f"-DGGML_VULKAN={'ON' if vulkan else 'OFF'}",
                    "-DCMAKE_BUILD_WITH_INSTALL_RPATH=ON", "-DCMAKE_INSTALL_RPATH=$ORIGIN"]
    if os.name == "nt":
        options += ["-A", "x64"]
    run("cmake", "-S", HERE, "-B", out, f"-DWHISPER_CPP={source.as_posix()}", *options)
    run("cmake", "--build", out, "--config", "Release", "--parallel", os.cpu_count() or 2)

    shutil.rmtree(target, ignore_errors=True)
    target.mkdir(parents=True)
    made = out / "bin" / "Release" if os.name == "nt" else out / "bin"
    for f in made.iterdir():
        if f.name.startswith("whisper-engine") or (".so" in f.name or f.suffix in (".dll", ".dylib")) and "parakeet" not in f.name:
            shutil.copy2(f, target)  # links become files, which every installer can carry
    if os.name == "nt":
        # Microsoft's runtime files, for computers that do not have them.
        where = Path(os.environ["ProgramFiles(x86)"]) / "Microsoft Visual Studio/Installer/vswhere.exe"
        vs = subprocess.check_output([where, "-latest", "-property", "installationPath"], text=True).strip()
        redist = max(Path(vs).glob("VC/Redist/MSVC/14.*/x64"))
        for f in ("*.CRT/msvcp140.dll", "*.CRT/vcruntime140.dll", "*.CRT/vcruntime140_1.dll", "*.OpenMP/vcomp140.dll"):
            shutil.copy(next(redist.glob(f)), target)
    shapes = HERE.glob("shapes/*.shape") if os.name == "nt" else []  # for its installer
    for f in (HERE / "vad.bin", HERE / "check.raw", *shapes):
        shutil.copy(f, target)
    shutil.copy(source / "LICENSE", target / "LICENSE.txt")


if __name__ == "__main__":
    root = HERE.parent
    build(Path(sys.argv[1]).resolve(), root / "build")
