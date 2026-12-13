#!/bin/bash
# Installs Cull.
#
#   curl -fsSL https://raw.githubusercontent.com/Melkeydev/cull/main/install.sh | bash
#
# It downloads the latest release, checks it against its published checksum, and puts Cull.app in
# /Applications (or ~/Applications when /Applications cannot be written to). Nothing else is
# installed and nothing runs with sudo. If there is no release to download it builds from source
# instead, which needs Apple's developer tools.
#
#   CULL_FROM_SOURCE=1     build from source even when a release exists
#   CULL_INSTALL_DIR=...   install somewhere other than an Applications folder
#   CULL_NO_OPEN=1         do not open Cull afterwards
#
# To uninstall: drag Cull.app to the Trash. Its own files are in
# ~/Library/Application Support/Cull and ~/Library/Logs/Cull.
set -euo pipefail

repo="https://github.com/Melkeydev/cull"
identifier="dev.melkey.Cull"

say() { printf '%s\n' "$*"; }
fail() { printf 'Cull was not installed: %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "Cull is a Mac app."
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 14 ] || fail "Cull needs macOS 14 or newer; this Mac has $(sw_vers -productVersion)."

if [ -n "${CULL_INSTALL_DIR:-}" ]; then
    destination=$CULL_INSTALL_DIR
elif [ -w /Applications ]; then
    destination=/Applications
else
    destination=$HOME/Applications
fi
mkdir -p "$destination"
target="$destination/Cull.app"

# Only ever replaces a copy of Cull, never something else that happens to have its name.
if [ -e "$target" ]; then
    found=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$target/Contents/Info.plist" 2>/dev/null || true)
    [ "$found" = "$identifier" ] || fail "$target exists and is not Cull. Move it aside and run this again."
    if pgrep -f "$target/Contents/MacOS/Cull" > /dev/null; then
        fail "Cull is open. Quit it and run this again."
    fi
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

download() {
    say "Downloading the latest release"
    curl -fsSL "$repo/releases/latest/download/Cull.zip" -o "$work/Cull.zip" 2>/dev/null || return 1
    curl -fsSL "$repo/releases/latest/download/Cull.zip.sha256" -o "$work/Cull.zip.sha256" 2>/dev/null || return 1
    (cd "$work" && shasum -a 256 -c Cull.zip.sha256 > /dev/null 2>&1) || fail "the download does not match its checksum."
    ditto -x -k "$work/Cull.zip" "$work/unpacked"
    built="$work/unpacked/Cull.app"
}

build() {
    say "Building from source"
    xcrun --find swift > /dev/null 2>&1 \
        || fail "building needs Apple's developer tools. Run 'xcode-select --install', then run this again."
    curl -fsSL "$repo/archive/refs/heads/main.tar.gz" | tar -xz -C "$work"
    (cd "$work/cull-main" && ./scripts/bundle.sh > "$work/build.log" 2>&1) \
        || { tail -20 "$work/build.log" >&2; fail "the build failed. It needs Swift 6 (Xcode 16 or its command line tools)."; }
    built="$work/cull-main/build/Cull.app"
}

if [ -n "${CULL_FROM_SOURCE:-}" ]; then
    build
else
    download || { say "No release to download."; build; }
fi

found=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$built/Contents/Info.plist" 2>/dev/null || true)
[ "$found" = "$identifier" ] || fail "what was fetched is not Cull."
codesign --verify --deep --strict "$built" 2>/dev/null || fail "the app's signature does not verify."

rm -rf "$target"
ditto "$built" "$target"
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$target/Contents/Info.plist")
say "Installed Cull $version in $destination"
[ -n "${CULL_NO_OPEN:-}" ] || open "$target"
