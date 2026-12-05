#!/bin/bash
# Zip a notarized Stats.app and write appcast.xml for a GitHub release.
#
# Usage: scripts/make-appcast.sh /path/to/Stats.app [output-dir]
#
# The zip is Stats-<marketing version>.zip. Publish that file and appcast.xml
# on the GitHub release tagged with the same marketing version. The enclosure
# URL is:
#   https://github.com/akirkland/Stats/releases/download/<version>/Stats-<version>.zip
#
# Signing uses the Sparkle EdDSA private key already stored in the login
# Keychain. Set SPARKLE_BIN to a directory that contains generate_appcast to
# skip the download.

set -euo pipefail

SPARKLE_VERSION="2.10.1"
FEED_REPO="akirkland/Stats"

if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "usage: scripts/make-appcast.sh /path/to/Stats.app [output-dir]" >&2
    exit 1
fi

app=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
if [[ $(basename "$app") != "Stats.app" || ! -d "$app" ]]; then
    echo "expected a Stats.app bundle, got: $1" >&2
    exit 1
fi

info="$app/Contents/Info.plist"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$info")
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$info")
if [[ -z "$version" || -z "$build" ]]; then
    echo "Stats.app is missing CFBundleShortVersionString or CFBundleVersion" >&2
    exit 1
fi

if [[ $# -eq 2 ]]; then
    output=$2
else
    root=$(cd "$(dirname "$0")/.." && pwd)
    output="$root/build/update"
fi
mkdir -p "$output"
output=$(cd "$output" && pwd)

if [[ -n "${SPARKLE_BIN:-}" ]]; then
    generate_appcast="${SPARKLE_BIN%/}/generate_appcast"
else
    cache="${HOME}/Library/Caches/Stats/Sparkle-${SPARKLE_VERSION}"
    generate_appcast="$cache/bin/generate_appcast"
    if [[ ! -x "$generate_appcast" ]]; then
        mkdir -p "$cache"
        archive=$(mktemp)
        curl -fsSL -o "$archive" \
            "https://github.com/sparkle-project/Sparkle/releases/download/${SPARKLE_VERSION}/Sparkle-${SPARKLE_VERSION}.tar.xz"
        tar -xJf "$archive" -C "$cache"
        rm -f "$archive"
    fi
fi

if [[ ! -x "$generate_appcast" ]]; then
    echo "generate_appcast not found at $generate_appcast" >&2
    exit 1
fi

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

archive_name="Stats-${version}.zip"
ditto -c -k --keepParent "$app" "$stage/$archive_name"

"$generate_appcast" \
    --download-url-prefix "https://github.com/${FEED_REPO}/releases/download/${version}/" \
    --maximum-deltas 0 \
    -o "$stage/appcast.xml" \
    "$stage"

mv -f "$stage/$archive_name" "$output/$archive_name"
mv -f "$stage/appcast.xml" "$output/appcast.xml"
trap - EXIT
rm -rf "$stage"

echo "Version ${version} (${build})"
echo "$output/$archive_name"
echo "$output/appcast.xml"
echo "GitHub release tag: ${version}"
