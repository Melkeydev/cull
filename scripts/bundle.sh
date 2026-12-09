#!/bin/bash
# Builds a release binary and wraps it as build/Cull.app (ad-hoc signed, for running locally).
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
codesign --force --sign - "$app"
echo "Built $app ($(du -sh "$app" | cut -f1))"
