#!/bin/bash
# Turns dist/whisper-subs/ into dist/WhisperSubtitles-macOS-<label>.pkg
# Usage: macos.sh <version> <label>
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1 label=$2 arch=$(uname -m)
mkdir -p build/scripts
cat > build/scripts/postinstall <<'P'
#!/bin/bash
# Runs as root; VLC's folders belong to whoever is logged in.
user=$(stat -f %Su /dev/console)
cd /
exec sudo -H -u "$user" "/Library/Application Support/WhisperSubtitles/whisper-subs" --install
P
chmod +x build/scripts/postinstall
pkgbuild --root dist/whisper-subs --install-location "/Library/Application Support/WhisperSubtitles" \
  --identifier io.github.consequencesunintended.whisper-vlc --version "$version" \
  --scripts build/scripts build/component.pkg
cat > build/distribution.xml <<X
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>Whisper Subtitles for VLC</title>
  <options customize="never" require-scripts="false" hostArchitectures="$arch"/>
  <domains enable_localSystem="true"/>
  <conclusion file="done.txt" mime-type="text/plain"/>
  <choices-outline><line choice="main"/></choices-outline>
  <choice id="main" title="Whisper Subtitles"><pkg-ref id="io.github.consequencesunintended.whisper-vlc"/></choice>
  <pkg-ref id="io.github.consequencesunintended.whisper-vlc" version="$version">component.pkg</pkg-ref>
</installer-gui-script>
X
mkdir -p build/resources
echo "Restart VLC and play a video. Settings are in the menu VLC > Extensions > Whisper Subtitles. The first video downloads the Whisper model (about 480 MB)." > build/resources/done.txt
productbuild --distribution build/distribution.xml --package-path build --resources build/resources \
  "dist/WhisperSubtitles-macOS-$label.pkg"
