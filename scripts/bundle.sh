#!/bin/bash
# Builds a release binary and wraps it as build/Cull.app. Ad-hoc signed, for running locally,
# unless CULL_SIGN_IDENTITY names a Developer ID to sign with for other Macs.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
app=build/Cull.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Cull" "$app/Contents/MacOS/Cull"
cp Support/Info.plist "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
cp -R Support/Fonts "$app/Contents/Resources/Fonts"
cp Support/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
if [ -n "${CULL_SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$CULL_SIGN_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi
echo "Built $app ($(du -sh "$app" | cut -f1))"
