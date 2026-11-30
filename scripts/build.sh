#!/bin/bash
# Sign with Developer ID, notarize, staple, and write Celeste.zip.
# Finder Get Info shows CFBundleShortVersionString. The stamp script puts the
# build number in that string, so the check below allows "1.0.0 (12)".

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
if [ "$short" != "$bundle_version" ]; then
  echo "CFBundleShortVersionString $short does not match CFBundleVersion $bundle_version" >&2
  exit 1
fi
case "$short" in
  "$version"|"$version ("*) ;;
  *)
    echo "built version $short does not start with VERSION $version" >&2
    exit 1
    ;;
esac

echo "Signing with: $SIGNING_IDENTITY"
# Xcode's Release identity is ad-hoc. Notarization needs a Developer ID
# signature, a timestamp, and no get-task-allow entitlement.
codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$app"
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
if [ -n "${APP_STORE_CONNECT_KEY_PATH:-}" ]; then
  xcrun notarytool submit "$root/Celeste.zip" \
    --key "$APP_STORE_CONNECT_KEY_PATH" \
    --key-id "$APP_STORE_CONNECT_KEY_ID" \
    --issuer "$APP_STORE_CONNECT_ISSUER_ID" \
    --wait
else
  xcrun notarytool submit "$root/Celeste.zip" \
    --keychain-profile "${KEYCHAIN_PROFILE:-AC_PASSWORD}" \
    --wait
fi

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
