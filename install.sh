#!/bin/bash
# Installs Cull.
#
#   curl -fsSL https://raw.githubusercontent.com/Melkeydev/cull/main/install.sh | bash
#
# It downloads the latest release, verifies it, and puts Cull.app in /Applications (or
# ~/Applications when /Applications cannot be written to). Nothing else is installed, nothing runs
# with sudo, and it refuses to run as root. If there is no release to download it builds from
# source instead, which needs Apple's developer tools.
#
# How the download is verified:
#   1. Against the SHA-256 checksum published with the release.
#   2. When the GitHub CLI (gh) is installed and signed in, against the release's build
#      attestation: a signed statement from GitHub that this exact file was built from this
#      repository by its release workflow. If that check runs and fails, nothing is installed.
#   3. Against Apple's code signature: the app must be signed with the Developer ID of Cull's
#      developer (Melkey, LLC, team 67H83UNKK2). A build from source is signed only for this Mac.
#
#   CULL_REQUIRE_ATTESTATION=1   refuse to install unless the attestation was checked and passed
#   CULL_FROM_SOURCE=1           build from source even when a release exists
#   CULL_INSTALL_DIR=...         install somewhere other than an Applications folder
#   CULL_NO_OPEN=1               do not open Cull afterwards
#
# To uninstall: drag Cull.app to the Trash. Its own files are in
# ~/Library/Application Support/Cull and ~/Library/Logs/Cull.
set -euo pipefail

slug="Melkeydev/cull"
repo="https://github.com/$slug"
identifier="dev.melkey.Cull"
# A release is signed with this team's Apple Developer ID. The requirement below is Apple's own
# wording for "a Developer ID Application certificate issued by Apple to this team".
team="67H83UNKK2"
signed_by="anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"$team\""
work=""
staging=""

say() { printf '%s\n' "$*"; }
fail() { printf 'Cull was not installed: %s\n' "$*" >&2; exit 1; }

# Only this run's own temporary folder and half-finished copy, by the exact paths it made.
clean_up() {
    [ -z "$work" ] || rm -rf "$work"
    [ -z "$staging" ] || rm -rf "$staging"
}

# HTTPS only, including after a redirect, so nothing is ever fetched in the clear.
fetch() {
    curl --proto '=https' --tlsv1.2 -fsSL --connect-timeout 10 --max-time 300 --retry 2 "$1" -o "$2"
}

bundle_identifier() {
    /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$1/Contents/Info.plist" 2> /dev/null || true
}

# 0: the attestation verifies. 1: it was checked and does not. 2: it could not be checked here.
attestation() {
    command -v gh > /dev/null 2>&1 || return 2
    gh auth status > /dev/null 2>&1 || return 2
    # Bound to this repository and to GitHub's own machines, so an attestation from anywhere else
    # does not count.
    gh attestation verify "$1" --repo "$slug" --deny-self-hosted-runners > /dev/null 2>&1 || return 1
}

download() {
    say "Downloading the latest release"
    fetch "$repo/releases/latest/download/Cull.zip" "$work/Cull.zip" 2> /dev/null || return 1
    fetch "$repo/releases/latest/download/Cull.zip.sha256" "$work/Cull.zip.sha256" 2> /dev/null || return 1

    local expected actual checked=0
    expected=$(cut -d' ' -f1 "$work/Cull.zip.sha256")
    actual=$(shasum -a 256 "$work/Cull.zip" | cut -d' ' -f1)
    [ -n "$expected" ] && [ "$expected" = "$actual" ] || fail "the download does not match its checksum."

    attestation "$work/Cull.zip" || checked=$?
    case $checked in
        0) say "Verified: checksum and build attestation" ;;
        1) fail "the download's build attestation does not verify, so it may not be what this repository built." ;;
        *)
            [ -z "${CULL_REQUIRE_ATTESTATION:-}" ] \
                || fail "CULL_REQUIRE_ATTESTATION is set, and checking needs the GitHub CLI, signed in (gh auth login)."
            say "Verified: checksum (install and sign in to the GitHub CLI to check the build attestation too)"
            ;;
    esac

    ditto -x -k "$work/Cull.zip" "$work/unpacked" || fail "the download could not be unpacked."
    [ "$(ls -A "$work/unpacked")" = "Cull.app" ] || fail "the download holds something other than Cull.app."
    built="$work/unpacked/Cull.app"
    codesign --verify --deep --strict -R="$signed_by" "$built" 2> /dev/null \
        || fail "the download is not signed by Cull's developer (Melkey, LLC, team $team)."
    say "Verified: signed by Melkey, LLC with an Apple Developer ID"
}

build() {
    say "Building the main branch from source"
    xcrun --find swift > /dev/null 2>&1 \
        || fail "building needs Apple's developer tools. Run 'xcode-select --install', then run this again."
    fetch "$repo/archive/refs/heads/main.tar.gz" "$work/source.tar.gz" || fail "the source could not be downloaded."
    tar -xzf "$work/source.tar.gz" -C "$work"
    (cd "$work/cull-main" && ./scripts/bundle.sh > "$work/build.log" 2>&1) \
        || { tail -20 "$work/build.log" >&2; fail "the build failed. It needs Swift 6 (Xcode 16 or newer)."; }
    built="$work/cull-main/build/Cull.app"
}

main() {
    [ "$(uname -s)" = "Darwin" ] || fail "Cull is a Mac app."
    # As root the app would belong to root, and every later step would run with more power than
    # it needs.
    [ "$(id -u)" -ne 0 ] || fail "run this without sudo. It never needs administrator access."
    local major
    major=$(sw_vers -productVersion | cut -d. -f1)
    [ "$major" -ge 14 ] || fail "Cull needs macOS 14 or newer; this Mac has $(sw_vers -productVersion)."

    local destination
    if [ -n "${CULL_INSTALL_DIR:-}" ]; then
        destination=$CULL_INSTALL_DIR
    elif [ -w /Applications ]; then
        destination=/Applications
    else
        destination=$HOME/Applications
    fi
    mkdir -p "$destination"
    local target="$destination/Cull.app"

    # Only ever replaces a real copy of Cull: not a link to somewhere else, and not something
    # else that happens to have its name.
    [ ! -L "$target" ] || fail "$target is a link (to a Homebrew copy?). Update that copy instead, or remove the link."
    if [ -e "$target" ]; then
        [ "$(bundle_identifier "$target")" = "$identifier" ] \
            || fail "$target exists and is not Cull. Move it aside and run this again."
        ! pgrep -f "$target/Contents/MacOS/Cull" > /dev/null || fail "Cull is open. Quit it and run this again."
    fi

    work=$(mktemp -d)
    trap clean_up EXIT

    if [ -n "${CULL_FROM_SOURCE:-}" ]; then
        build
    else
        download || { say "No release to download."; build; }
    fi

    [ -d "$built" ] && [ ! -L "$built" ] || fail "what was fetched is not an app."
    [ "$(bundle_identifier "$built")" = "$identifier" ] || fail "what was fetched is not Cull."
    codesign --verify --deep --strict "$built" 2> /dev/null || fail "the app's signature does not verify."

    # Copied in beside the old one and swapped at the end, so a failure part-way leaves the
    # installed copy as it was.
    staging="$destination/.Cull.app.installing.$$"
    ditto "$built" "$staging"
    rm -rf "$target"
    mv "$staging" "$target"
    staging=""

    local version
    version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$target/Contents/Info.plist")
    say "Installed Cull $version in $destination"
    [ -n "${CULL_NO_OPEN:-}" ] || open "$target"
}

# The last line, so a download cut short never runs half a script.
main "$@"
