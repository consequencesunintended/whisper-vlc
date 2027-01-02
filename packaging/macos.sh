#!/bin/bash
# Turns dist/subahead/ into dist/subahead-vlc-<version>-macOS-<label>.pkg
# Usage: macos.sh <version> <label> <newest macOS it may require>
# Signed and checked by Apple if SIGN=1, which needs keychain.sh and APPLE_API_KEY,
# APPLE_API_KEY_ID and APPLE_API_ISSUER.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1 label=$2 allowed=$3 arch=$(uname -m)
mkdir -p build/scripts

# Apple wants its "hardened runtime" on every program. It is also on without
# certificates, so that the tests always run with it.
if [ "${SIGN:-}" = 1 ]; then
  identity() { security find-identity -v | sed -n "s/.*\"\(Developer ID $1: .*\)\"/\1/p" | head -1; }
  sign=(--sign "$(identity Application)" --timestamp)
  sign_pkg=(--sign "$(identity Installer)" --timestamp)
else
  # A program may only load libraries of its own developer, and here there is none.
  cat > build/unsigned.plist <<'X'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>com.apple.security.cs.disable-library-validation</key><true/></dict></plist>
X
  sign=(--sign - --timestamp=none --entitlements build/unsigned.plist)
  sign_pkg=()
fi
sign() {
  local try
  for try in 1 2 3 4 5; do
    if codesign --force --options runtime "${sign[@]}" "$1" 2> build/codesign.txt; then
      codesign --verify --strict "$1"
      return
    fi
    cat build/codesign.txt # Apple's time server, for one, is not always there
    sleep $((try * 5))
  done
  echo "::error::Could not sign $1"
  exit 1
}
count=0
while IFS= read -r -d '' f; do
  if [[ $(file -b "$f") == Mach-O* ]]; then sign "$f"; count=$((count + 1)); fi
done < <(find dist/subahead -type f -print0)
echo "Signed $count files"
codesign -dvv dist/subahead/subahead 2>&1 | grep -E "flags|Authority|Timestamp|TeamIdentifier"

# The oldest macOS that every bundled library supports.
needs=$(find dist/subahead -type f \( -name '*.so' -o -name '*.dylib' -o -name Python -o -name subahead -o -name whisper-engine \) -print0 |
  while IFS= read -r -d '' f; do
    v=$(otool -arch "$arch" -l "$f" | awk '/LC_BUILD_VERSION/{b=1} /LC_VERSION_MIN_MACOSX/{m=1} b&&$1=="minos"{print $2; exit} m&&$1=="version"{print $2; exit}')
    echo "${v:-0} $f"
  done | sort -t. -k1,1n -k2,2n | tee build/minos.txt | tail -1 | cut -d' ' -f1)
tail -5 build/minos.txt
echo "Needs macOS $needs"
if [ "${needs%%.*}" -gt "$allowed" ]; then echo "Must run on macOS $allowed"; exit 1; fi
cat > build/scripts/postinstall <<'P'
#!/bin/bash
# Runs as root; VLC's folders belong to whoever is logged in.
user=$(stat -f %Su /dev/console)
cd /
# Its name up to version 1.8.1.
rm -rf "/Applications/Uninstall Whisper Subtitles.app"
sudo -H -u "$user" "/Library/Application Support/SubAhead/subahead" --install
status=$?
# The folder of versions up to 1.9.0.
if [ $status = 0 ]; then
  rm -rf "/Library/Application Support/WhisperSubtitles"
  # Goes on after the installer has finished.
  sudo -H -u "$user" nohup "/Library/Application Support/SubAhead/subahead" --download </dev/null >/dev/null 2>&1 &
fi
exit $status
P
chmod +x build/scripts/postinstall
# Otherwise macOS may install Python over a copy it finds elsewhere on the disk.
pkgbuild --analyze --root dist/subahead build/main.plist
for ((i = 0; ; i++)); do
  plutil -extract "$i" xml1 -o /dev/null build/main.plist 2>/dev/null || break
  plutil -replace "$i.BundleIsRelocatable" -bool NO build/main.plist
done
pkgbuild --root dist/subahead --component-plist build/main.plist --install-location "/Library/Application Support/SubAhead" \
  --identifier io.github.consequencesunintended.whisper-vlc --version "$version" \
  --scripts build/scripts build/component.pkg

# The uninstaller, a small app for the Applications folder.
app="build/apps/Uninstall SubAhead for VLC.app"
rm -rf build/apps && mkdir -p build/apps
osacompile -o "$app" packaging/uninstaller/main.applescript
cp packaging/uninstaller/remove.sh "$app/Contents/Resources/"
plutil -replace CFBundleIdentifier -string io.github.consequencesunintended.whisper-vlc.uninstaller "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
sign "$app"
# Otherwise macOS may install it over a copy it finds elsewhere on the disk.
pkgbuild --analyze --root build/apps build/apps.plist
plutil -replace 0.BundleIsRelocatable -bool NO build/apps.plist
pkgbuild --root build/apps --component-plist build/apps.plist --install-location /Applications \
  --identifier io.github.consequencesunintended.whisper-vlc.uninstaller --version "$version" build/uninstaller.pkg

cat > build/distribution.xml <<X
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>SubAhead for VLC</title>
  <options customize="never" require-scripts="false" hostArchitectures="$arch"/>
  <allowed-os-versions><os-version min="$needs"/></allowed-os-versions>
  <domains enable_localSystem="true"/>
  <conclusion file="done.txt" mime-type="text/plain"/>
  <choices-outline><line choice="main"/></choices-outline>
  <choice id="main" title="SubAhead"><pkg-ref id="io.github.consequencesunintended.whisper-vlc"/><pkg-ref id="io.github.consequencesunintended.whisper-vlc.uninstaller"/></choice>
  <pkg-ref id="io.github.consequencesunintended.whisper-vlc" version="$version">component.pkg</pkg-ref>
  <pkg-ref id="io.github.consequencesunintended.whisper-vlc.uninstaller" version="$version">uninstaller.pkg</pkg-ref>
</installer-gui-script>
X
mkdir -p build/resources
echo "Restart VLC and play a video. Settings are in the menu VLC > Extensions > SubAhead. If this Mac does not have the Whisper model yet, it is being downloaded now, which can take a few minutes. You can close this window. To remove it later, open Uninstall SubAhead for VLC in your Applications folder." > build/resources/done.txt
pkg="dist/subahead-vlc-$version-macOS-$label.pkg"
productbuild --distribution build/distribution.xml --package-path build --resources build/resources \
  ${sign_pkg[@]+"${sign_pkg[@]}"} "$pkg"

if [ "${SIGN:-}" = 1 ]; then
  key=$(mktemp)
  trap 'rm -f "$key"' EXIT
  printf '%s\n' "$APPLE_API_KEY" > "$key"
  apple=(--key "$key" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER")
  xcrun notarytool submit "$pkg" "${apple[@]}" --wait --timeout 40m --output-format json | tee build/apple.json || true
  if [ "$(plutil -extract status raw build/apple.json)" != Accepted ]; then
    xcrun notarytool log "$(plutil -extract id raw build/apple.json)" "${apple[@]}" || true
    echo "::error::Apple did not approve the installer"
    exit 1
  fi
  xcrun stapler staple "$pkg"
  spctl --assess --type install -vv "$pkg"
fi
