#!/bin/bash
# Finder Get Info shows CFBundleShortVersionString, so the build number is
# included there. CFBundleVersion stays a plain integer. Sparkle compares that
# integer. The About panel is given the marketing version and this integer as
# separate fields, so it prints the build once.
#
# Release advances BuildNumber.txt by one. Debug writes the current number and
# leaves the file alone, so tests do not burn a number.

set -euo pipefail

counter_file="${SRCROOT:?}/BuildNumber.txt"
plist="${TARGET_BUILD_DIR:?}/${INFOPLIST_PATH:?}"
marketing="${MARKETING_VERSION:?}"

if [ ! -f "$counter_file" ]; then
  echo "error: missing ${counter_file}" >&2
  exit 1
fi
if [ ! -f "$plist" ]; then
  echo "error: built Info.plist is missing at ${plist}" >&2
  exit 1
fi

read_counter() {
  local value
  value=$(tr -cd '0-9' < "$counter_file")
  if [ -z "$value" ]; then
    echo "error: ${counter_file} has no build number" >&2
    exit 1
  fi
  printf '%s' "$value"
}

apply_version() {
  local number="$1"
  local visible="${marketing} (${number})"
  plutil -replace CFBundleShortVersionString -string "$visible" "$plist"
  plutil -replace CFBundleVersion -string "$number" "$plist"
  echo "Celeste version ${visible}"
}

if [ "${CONFIGURATION:-}" != "Release" ]; then
  apply_version "$(read_counter)"
  exit 0
fi

# GitHub Actions sets this to the workflow run number. A local Release build
# leaves it empty and advances BuildNumber.txt instead.
if [ -n "${CELESTE_BUILD_NUMBER:-}" ]; then
  apply_version "$CELESTE_BUILD_NUMBER"
  exit 0
fi

# A universal build can run this phase once per architecture. The first pass
# claims the next number. A later pass in the same build writes that number.
stamp_root="${OBJROOT:-${PROJECT_TEMP_DIR:-/tmp}}/celeste-build-stamps"
mkdir -p "$stamp_root"
token=""
if [ -n "${OBJROOT:-}" ]; then
  newest=$(ls -t "${OBJROOT}/XCBuildData/"*.xcbuilddata/build-request.json 2>/dev/null | head -1 || true)
  if [ -n "${newest}" ]; then
    token=$(stat -f %m "$newest")
  fi
fi

lock="${stamp_root}/lock"
tries=0
while ! mkdir "$lock" 2>/dev/null; do
  tries=$((tries + 1))
  if [ "$tries" -gt 100 ]; then
    echo "error: timed out waiting for the build number lock" >&2
    exit 1
  fi
  sleep 0.05
done
trap 'rmdir "$lock" 2>/dev/null || true' EXIT

if [ -n "$token" ] && [ -f "${stamp_root}/${token}" ]; then
  next=$(tr -cd '0-9' < "${stamp_root}/${token}")
else
  next=$(( $(read_counter) + 1 ))
  printf '%s\n' "$next" > "$counter_file"
  if [ -n "$token" ]; then
    printf '%s\n' "$next" > "${stamp_root}/${token}"
  fi
fi

trap - EXIT
rmdir "$lock" 2>/dev/null || true

if [ -z "${next}" ]; then
  echo "error: empty build number" >&2
  exit 1
fi

apply_version "$next"
