#!/bin/bash
# Builds Cull and zips it for a release as build/Cull-<version>.zip.
#
#   CULL_SIGN_IDENTITY   a "Developer ID Application: ..." identity. Without it the build is
#                        ad-hoc signed and macOS will block it on other Macs.
#   CULL_NOTARY_PROFILE  a notarytool keychain profile (xcrun notarytool store-credentials).
#                        With it the zip is notarised and the ticket stapled to the app.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/bundle.sh
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" build/Cull.app/Contents/Info.plist)
zip="build/Cull-$version.zip"
rm -f "$zip"
ditto -c -k --keepParent build/Cull.app "$zip"

if [ -n "${CULL_NOTARY_PROFILE:-}" ]; then
    [ -n "${CULL_SIGN_IDENTITY:-}" ] || { echo "Notarising needs CULL_SIGN_IDENTITY too." >&2; exit 1; }
    xcrun notarytool submit "$zip" --keychain-profile "$CULL_NOTARY_PROFILE" --wait
    xcrun stapler staple build/Cull.app
    rm -f "$zip"
    ditto -c -k --keepParent build/Cull.app "$zip"
fi
echo "Wrote $zip ($(du -h "$zip" | cut -f1 | tr -d ' '))"
