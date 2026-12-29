#!/bin/bash
# Builds a release binary and wraps it as build/Cull.app. Ad-hoc signed, for running locally,
# unless CULL_SIGN_IDENTITY names a Developer ID to sign with for other Macs.
# With --preview, build an independent, always ad hoc signed Cull Preview.app alongside it.
#
#   CULL_BUILD_FLAGS   extra flags for `swift build`, for example "--arch arm64 --arch x86_64"
#                      for a build that runs on both kinds of Mac, or "--disable-sandbox" when
#                      something else (Homebrew) is already sandboxing the build.
set -euo pipefail
cd "$(dirname "$0")/.."

name=Cull
if [ "$#" -eq 1 ] && [ "$1" = --preview ]; then
    name="Cull Preview"
    unset CULL_SIGN_IDENTITY
elif [ "$#" -ne 0 ]; then
    echo "Usage: $0 [--preview]" >&2
    exit 2
fi
app="build/$name.app"
plist="$app/Contents/Info.plist"
if [ "$name" = "Cull Preview" ]; then
    identifier=dev.melkey.CullPreview
    if [[ -L build || -L "$app" ||
        ( -e "$app" && "$(plutil -extract CFBundleIdentifier raw "$plist")" != "$identifier" ) ]]; then
        echo "Cannot replace an unrelated app or link at $app." >&2
        exit 1
    fi
fi

# shellcheck disable=SC2086
swift build -c release ${CULL_BUILD_FLAGS:-}
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
# shellcheck disable=SC2086
cp "$(swift build -c release ${CULL_BUILD_FLAGS:-} --show-bin-path)/Cull" "$app/Contents/MacOS/$name"
cp Support/Info.plist "$plist"
if [ "$name" = "Cull Preview" ]; then
    plutil -replace CFBundleIdentifier -string "$identifier" "$plist"
    plutil -replace CFBundleName -string "$name" "$plist"
    plutil -replace CFBundleExecutable -string "$name" "$plist"
fi
mkdir -p "$app/Contents/Resources"
cp -R Support/Fonts "$app/Contents/Resources/Fonts"
cp Support/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
skill="$app/Contents/Resources/cull"
mkdir -p "$skill/agents" "$skill/scripts"
cp skills/cull/SKILL.md "$skill/"
cp skills/cull/agents/openai.yaml "$skill/agents/"
cp skills/cull/scripts/cull "$skill/scripts/"
if [ -n "${CULL_SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --entitlements Support/Cull.entitlements \
        --sign "$CULL_SIGN_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi
echo "Built $app ($(du -sh "$app" | cut -f1))"
