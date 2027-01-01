#!/bin/bash
# Turns dist/whisper-subs/ into dist/vlc-whisper-<version>-Linux-x64.deb
# Usage: linux.sh <version>
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1 root=build/deb
rm -rf "$root"
mkdir -p "$root"/{DEBIAN,usr/lib,usr/bin,usr/share/doc/vlc-whisper}
cp -a dist/whisper-subs "$root/usr/lib/vlc-whisper"
install -m 755 packaging/linux/vlc-whisper "$root/usr/bin/"
install -m 755 packaging/linux/{postinst,prerm} "$root/DEBIAN/"
ln -s ../../../lib/vlc-whisper/licenses/LICENSE "$root/usr/share/doc/vlc-whisper/copyright"

# The oldest C library that every bundled program supports.
needs=$(find "$root/usr/lib" -type f -print0 | xargs -0 sh -c 'objdump -T "$@" 2>/dev/null || true' _ |
  grep -oE 'GLIBC_2\.[0-9]+' | sort -uV | tail -1 | cut -d_ -f2)
echo "Needs glibc $needs"
if [ "$(printf '%s\n' "$needs" "${NEWEST_GLIBC:-9}" | sort -V | tail -1)" != "${NEWEST_GLIBC:-9}" ]; then
  echo "Must run with glibc $NEWEST_GLIBC"; exit 1
fi
cat > "$root/DEBIAN/control" <<C
Package: vlc-whisper
Version: $version
Architecture: amd64
Maintainer: touchthemirror <touchthemirror@users.noreply.github.com>
Installed-Size: $(du -sk "$root/usr" | cut -f1)
Section: video
Priority: optional
Homepage: https://github.com/touchthemirror/whisper-vlc
Depends: vlc (>= 3.0), vlc (<< 4), libc6 (>= $needs), libgomp1, libstdc++6
Recommends: libvulkan1, mesa-vulkan-drivers
Description: live translated subtitles for VLC
 Translates the speech in a video to English subtitles while it plays, with
 Whisper, on this computer. Not an official VideoLAN project.
C
find "$root" -type d -exec chmod 755 {} +
chmod -R go-w,a+rX "$root"
mkdir -p dist
dpkg-deb --root-owner-group -Zxz --build "$root" "dist/vlc-whisper-$version-Linux-x64.deb"
