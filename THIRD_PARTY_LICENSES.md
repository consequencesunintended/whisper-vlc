# Third-party licenses

The code in this repository is under the [MIT license](LICENSE). The installers also
contain the software below, which keeps its own license. The full texts are installed with
the program, in its `licenses` folder:

- Windows: `%LOCALAPPDATA%\Programs\WhisperSubtitles\licenses`
- macOS: `/Library/Application Support/WhisperSubtitles/licenses`
- Linux: `/usr/lib/subahead-vlc/licenses`

Texts that the packages do not carry themselves are kept in
[packaging/licenses](packaging/licenses). VLC and the Whisper models are not included in the
installers.

The Windows installer also contains Microsoft's Visual C++ runtime, under
[Microsoft's terms](https://visualstudio.microsoft.com/license-terms/). It is the only part
that is not open source.

## Audio decoding: FFmpeg and its libraries

These come inside the [PyAV](https://github.com/PyAV-Org/PyAV) 19.1.0 package (BSD), built by
[pyav-ffmpeg 9.1-2](https://github.com/PyAV-Org/pyav-ffmpeg/tree/9.1-2), whose `scripts`
folder holds the build instructions. This FFmpeg includes x264 and x265, so treat the set as
covered by the GPL.

| Component | License | Text | Source code |
| --- | --- | --- | --- |
| FFmpeg 9.1 | LGPL 3 or later | `ffmpeg`, `LGPL-3.0`, `GPL-3.0` | [ffmpeg-9.1.tar.xz](https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz) |
| x264 | GPL 2 or later | `GPL-2.0` | [0480cb05](https://code.videolan.org/videolan/x264/-/archive/0480cb05fa188d37ae87e8f4fd8f1aea3711f7ee/x264-0480cb05fa188d37ae87e8f4fd8f1aea3711f7ee.tar.bz2) |
| x265 4.3 | GPL 2 or later | `GPL-2.0` | [x265_4.3.tar.gz](https://github.com/Multicorewareinc/x265/releases/download/4.3/x265_4.3.tar.gz) |
| bwlame 4.1.0 (from LAME) | LGPL 2 or later | `LGPL-2.1` | its page was taken down; original: [LAME](https://lame.sourceforge.io/) |
| FriBidi 1.0.18 | LGPL 2.1 or later | `fribidi` | [fribidi-1.0.18.tar.xz](https://github.com/fribidi/fribidi/releases/download/v1.0.18/fribidi-1.0.18.tar.xz) |
| GNU libiconv (Windows) | LGPL 2.1 or later | `LGPL-2.1` | [libiconv](https://ftp.gnu.org/gnu/libiconv/) |
| GCC runtime (Windows) | GPL 3 with the GCC runtime exception | `GPL-3.0`, `gcc-runtime-exception` | [gcc](https://ftp.gnu.org/gnu/gcc/) |
| dav1d 1.5.5 | BSD | `dav1d` | [1.5.5](https://code.videolan.org/videolan/dav1d/-/archive/1.5.5/dav1d-1.5.5.tar.bz2) |
| SVT-AV1 4.3.0 | BSD Clear, AOM patent license | `svt-av1`, `svt-av1-patents` | [v4.3.0](https://gitlab.com/AOMediaCodec/SVT-AV1/-/archive/v4.3.0/SVT-AV1-v4.3.0.tar.bz2) |
| libvpx 1.17.0 | BSD | `libvpx`, `libvpx-patents` | [v1.17.0](https://github.com/webmproject/libvpx/archive/refs/tags/v1.17.0.tar.gz) |
| libwebp 1.6.0 | BSD | `libwebp`, `libwebp-patents` | [v1.6.0](https://github.com/webmproject/libwebp/archive/refs/tags/v1.6.0.tar.gz) |
| VMAF 3.2.1 | BSD+Patent | `libvmaf` | [v3.2.1](https://github.com/Netflix/vmaf/archive/refs/tags/v3.2.1.tar.gz) |
| Opus 1.6.1 | BSD | `opus` | [opus-1.6.1.tar.gz](https://ftp.osuosl.org/pub/xiph/releases/opus/opus-1.6.1.tar.gz) |
| libass 0.17.5 | ISC | `libass` | [libass-0.17.5.tar.xz](https://github.com/libass/libass/releases/download/0.17.5/libass-0.17.5.tar.xz) |
| FreeType 2.15.0 | FreeType License | `freetype` | [freetype-2.15.0.tar.xz](https://download.savannah.gnu.org/releases/freetype/freetype-2.15.0.tar.xz) |
| HarfBuzz 15.2.0 | MIT (old style) | `harfbuzz` | [harfbuzz-15.2.0.tar.xz](https://github.com/harfbuzz/harfbuzz/releases/download/15.2.0/harfbuzz-15.2.0.tar.xz) |
| libunibreak 8.0.1 | zlib | `libunibreak` | [libunibreak-8.0.1.tar.gz](https://github.com/adah1972/libunibreak/releases/download/libunibreak_8_0_1/libunibreak-8.0.1.tar.gz) |
| Intel VPL 2.17.0 (Windows, Linux) | MIT | `libvpl` | [v2.17.0](https://github.com/intel/libvpl/archive/refs/tags/v2.17.0.tar.gz) |
| zlib (Windows) | zlib | `zlib` | [zlib](https://github.com/madler/zlib) |
| GnuTLS 3.8.14 (Linux) | LGPL 2.1 or later | `LGPL-2.1` | [gnutls-3.8.14.tar.xz](https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.14.tar.xz) |
| Nettle 4.0 (Linux) | LGPL 3 or GPL 2, or later | `LGPL-3.0`, `GPL-2.0` | [nettle-4.0.tar.gz](https://ftp.gnu.org/gnu/nettle/nettle-4.0.tar.gz) |
| GMP 6.3.0 (Linux) | LGPL 3 or GPL 2, or later | `LGPL-3.0`, `GPL-2.0` | [gmp-6.3.0.tar.xz](https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz) |
| libunistring 1.5 (Linux) | LGPL 3 or GPL 2, or later | `LGPL-3.0`, `GPL-2.0` | [libunistring-1.5.tar.gz](https://ftp.gnu.org/gnu/libunistring/libunistring-1.5.tar.gz) |
| GNU Libtasn1 4.21.0 (Linux) | LGPL 2.1 or later | `LGPL-2.1` | [libtasn1-4.21.0.tar.gz](https://ftp.gnu.org/gnu/libtasn1/libtasn1-4.21.0.tar.gz) |
| ALSA library 1.2.16.1 (Linux) | LGPL 2.1 or later | `LGPL-2.1` | [alsa-lib-1.2.16.1.tar.bz2](https://www.alsa-project.org/files/pub/lib/alsa-lib-1.2.16.1.tar.bz2) |
| libdrm, libxcb, libXau (Linux) | MIT | `libdrm`, `libxcb`, `libxau` | [libdrm](https://gitlab.freedesktop.org/mesa/drm), [X.Org](https://www.x.org/releases/individual/lib/) |
| winpthreads (Windows) | MIT and BSD | `winpthreads` | [mingw-w64](https://github.com/mingw-w64/mingw-w64) |

Portions of this software are copyright The FreeType Project (https://freetype.org).
All rights reserved.

## Speech recognition

| Component | License | Text |
| --- | --- | --- |
| [whisper.cpp](https://github.com/ggml-org/whisper.cpp) 1.9.6 | MIT | `whisper.cpp` |
| [Silero VAD](https://github.com/snakers4/silero-vad) model | MIT | `silero-vad` |

The engine checks itself with a recording of John F. Kennedy's 1961 inaugural address, which
is in the public domain.

## Python and its packages

[Python](https://www.python.org/) 3.12 is under the PSF License (`python`). The exact
packages and versions are in [packaging/requirements.txt](packaging/requirements.txt). The
texts are in `python-packages`; some of these are only used to build the installer.

| License | Packages |
| --- | --- |
| MIT | altgraph, anyio, filelock, h11, macholib, pefile, PyYAML, setuptools, truststore |
| BSD | av, click, colorama, fsspec, httpcore2, httpx2, idna, pywin32-ctypes |
| BSD and others | numpy, which includes OpenBLAS (listed in its text) |
| Apache 2.0 | hf-xet, huggingface-hub |
| Apache 2.0 or BSD | packaging |
| MPL 2.0 and MIT | tqdm ([source](https://github.com/tqdm/tqdm)) |
| PSF | typing-extensions |
| GPL 2 or later, with an exception for bundled programs | PyInstaller, pyinstaller-hooks-contrib |

On Linux, Python also brings a few libraries from Ubuntu, such as OpenSSL and SQLite. Their
texts are in `system`.

## Installer

The Windows installer is made with [Inno Setup](https://jrsoftware.org/isinfo.php)
(`inno-setup`).
