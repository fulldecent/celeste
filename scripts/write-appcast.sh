#!/bin/bash
# Sign dist/Celeste.zip with the Sparkle EdDSA key and write dist/appcast.xml.
# SPARKLE_PRIVATE_KEY is the key exported from the login keychain. The public
# half is SUPublicEDKey in Info.plist. TAG is the GitHub release, such as 1.0.2.

set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

zip="dist/Celeste.zip"
sign="${SPARKLE_SIGN_UPDATE:?}"
tag="${TAG:?}"
key="${SPARKLE_PRIVATE_KEY:?}"

if [ ! -f "$zip" ]; then
  echo "error: missing $zip" >&2
  exit 1
fi

plist=$(mktemp -d)
ditto -x -k "$zip" "$plist"
app_plist="$plist/Celeste.app/Contents/Info.plist"
short=$(plutil -extract CFBundleShortVersionString raw -o - "$app_plist")
build=$(plutil -extract CFBundleVersion raw -o - "$app_plist")
rm -rf "$plist"

if ! [[ "$build" =~ ^[0-9]+$ ]]; then
  echo "error: CFBundleVersion $build is not an integer" >&2
  exit 1
fi

signature=$(printf '%s' "$key" | tr -d '\n' | "$sign" --ed-key-file - -p "$zip")
bytes=$(stat -f '%z' "$zip")
published=$(date -u '+%a, %d %b %Y %H:%M:%S +0000')
url="https://github.com/fulldecent/celeste/releases/download/${tag}/Celeste.zip"

cat > dist/appcast.xml <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Celeste</title>
    <link>https://github.com/fulldecent/celeste/releases/latest/download/appcast.xml</link>
    <description>Celeste updates</description>
    <language>en</language>
    <item>
      <title>Version ${short}</title>
      <pubDate>${published}</pubDate>
      <sparkle:version>${build}</sparkle:version>
      <sparkle:shortVersionString>${short}</sparkle:shortVersionString>
      <enclosure url="${url}" sparkle:edSignature="${signature}" length="${bytes}" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
EOF

echo "appcast ${short} build ${build}"
