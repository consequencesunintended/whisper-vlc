#!/bin/bash
# Makes the Apple certificates usable for macos.sh, in a keychain of their own.
#   keychain.sh add      reads APPLE_CERTIFICATES (a .p12 file in base64) and
#                        APPLE_CERTIFICATES_PASSWORD
#   keychain.sh remove
set -euo pipefail
keychain="$RUNNER_TEMP/signing.keychain-db" p12="$RUNNER_TEMP/certificates.p12"

if [ "$1" = remove ]; then
  security delete-keychain "$keychain" 2>/dev/null || true
  rm -f "$p12"
  exit
fi
trap 'rm -f "$p12"' EXIT
password=$(openssl rand -hex 20)
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -t 7200 "$keychain"
security unlock-keychain -p "$password" "$keychain"
(umask 077; tr -d '[:space:]' <<<"$APPLE_CERTIFICATES" | base64 -D > "$p12")
# Both imports fail on a certificate that is already there, which does no harm.
# Whether everything needed arrived is checked at the end.
security import "$p12" -k "$keychain" -P "$APPLE_CERTIFICATES_PASSWORD" -f pkcs12 \
  -T /usr/bin/codesign -T /usr/bin/productbuild || echo "(importing the certificates: code $?)"
# Apple's certificate that vouches for them, which not every Mac has.
curl -sSf -o "$RUNNER_TEMP/g2.cer" https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer
security import "$RUNNER_TEMP/g2.cer" -k "$keychain" || echo "(importing Apple's certificate: code $?)"
# Without this, macOS asks on the screen whether the tools may use the keys.
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" login.keychain-db
echo "Keys: $(security find-identity "$keychain" | grep -c '"Developer ID') entries, valid: $(security find-identity -v "$keychain" | grep -c '"Developer ID')"
for kind in Application Installer; do
  if ! security find-identity -v "$keychain" | grep -q "\"Developer ID $kind: "; then
    echo "::error::APPLE_CERTIFICATES has no valid 'Developer ID $kind' certificate with its private key"
    exit 1
  fi
done
