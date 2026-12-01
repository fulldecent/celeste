#!/bin/bash
# Sign with Developer ID, notarize, staple, and write Celeste.zip.
# Finder Get Info shows CFBundleShortVersionString, for example "1.0.2 (12)".
# CFBundleVersion is the plain integer Sparkle compares.

set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

SIGNING_IDENTITY="${SIGNING_IDENTITY:-Developer ID Application: William Entriken (8Q693ZG5RN)}"
version=$(grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' VERSION | head -1)
app="$root/build/Build/Products/Release/Celeste.app"

xcodebuild \
  -project Celestial.xcodeproj \
  -scheme Celestial \
  -configuration Release \
  -derivedDataPath build \
  -destination 'platform=macOS' \
  MARKETING_VERSION="$version" \
  build

short=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")
bundle_version=$(plutil -extract CFBundleVersion raw -o - "$app/Contents/Info.plist")
case "$short" in
  "$version ($bundle_version)") ;;
  *)
    echo "built version $short is not $version ($bundle_version)" >&2
    exit 1
    ;;
esac
if ! [[ "$bundle_version" =~ ^[0-9]+$ ]]; then
  echo "CFBundleVersion $bundle_version is not an integer" >&2
  exit 1
fi

echo "Signing with: $SIGNING_IDENTITY"
# Xcode's Release identity is ad-hoc. Notarization needs a Developer ID
# signature and a timestamp on every Mach-O, including Sparkle's Autoupdate
# helper. Sign the helper first, then the bundles from the inside out.
sign_item() {
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$1"
}
while IFS= read -r helper; do
  sign_item "$helper"
done < <(find "$app/Contents" -type f -name Autoupdate)
while IFS= read -r bundle; do
  sign_item "$bundle"
done < <(find "$app/Contents" \( -name '*.xpc' -o -name '*.app' -o -name '*.framework' \) -print | awk '{ print length($0) "\t" $0 }' | sort -nr | cut -f2-)
sign_item "$app"
codesign --verify --strict --verbose=2 "$app"
if codesign -d --entitlements :- "$app" 2>/dev/null | grep -q get-task-allow; then
  echo "signature still has get-task-allow" >&2
  exit 1
fi

ditto -c -k --keepParent "$app" "$root/Celeste.zip"

echo "Submitting for notarization..."
# This machine uses the notarytool keychain profile AC_PASSWORD.
# GitHub Actions sets the team API key variables instead.
# An individual key cannot call notarytool.
notary_log=$(mktemp)
set +e
if [ -n "${APP_STORE_CONNECT_KEY_PATH:-}" ]; then
  xcrun notarytool submit "$root/Celeste.zip" \
    --key "$APP_STORE_CONNECT_KEY_PATH" \
    --key-id "$APP_STORE_CONNECT_KEY_ID" \
    --issuer "$APP_STORE_CONNECT_ISSUER_ID" \
    --wait | tee "$notary_log"
  notary_status=${PIPESTATUS[0]}
else
  xcrun notarytool submit "$root/Celeste.zip" \
    --keychain-profile "${KEYCHAIN_PROFILE:-AC_PASSWORD}" \
    --wait | tee "$notary_log"
  notary_status=${PIPESTATUS[0]}
fi
set -e
if [ "$notary_status" -ne 0 ] || grep -q "status: Invalid" "$notary_log"; then
  echo "notarization was rejected" >&2
  rm -f "$notary_log"
  exit 1
fi
rm -f "$notary_log"

echo "Stapling notarization ticket..."
xcrun stapler staple "$app"
xcrun stapler validate "$app"
# Gatekeeper assessment has to follow stapling. Before the ticket is
# stapled, spctl rejects a Developer ID app and the script would stop
# before notarization.
spctl --assess --type execute --verbose=2 "$app"

rm -f "$root/Celeste.zip"
ditto -c -k --keepParent "$app" "$root/Celeste.zip"

echo "Build complete: Celeste.zip"
