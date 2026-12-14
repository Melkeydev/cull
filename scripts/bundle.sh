#!/bin/bash
# Builds a release binary and wraps it as build/Cull.app. Ad-hoc signed, for running locally,
# unless CULL_SIGN_IDENTITY names a Developer ID to sign with for other Macs.
#
#   CULL_BUILD_FLAGS   extra flags for `swift build`, for example "--arch arm64 --arch x86_64"
#                      for a build that runs on both kinds of Mac, or "--disable-sandbox" when
#                      something else (Homebrew) is already sandboxing the build.
set -euo pipefail
cd "$(dirname "$0")/.."

# shellcheck disable=SC2086
swift build -c release ${CULL_BUILD_FLAGS:-}
app=build/Cull.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
# shellcheck disable=SC2086
cp "$(swift build -c release ${CULL_BUILD_FLAGS:-} --show-bin-path)/Cull" "$app/Contents/MacOS/Cull"
cp Support/Info.plist "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
cp -R Support/Fonts "$app/Contents/Resources/Fonts"
cp Support/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
if [ -n "${CULL_SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --entitlements Support/Cull.entitlements \
        --sign "$CULL_SIGN_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi
echo "Built $app ($(du -sh "$app" | cut -f1))"
