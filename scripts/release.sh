#!/bin/bash
# Builds Cull for both kinds of Mac and zips it for a release as build/Cull.zip, with its checksum.
#
#   CULL_SIGN_IDENTITY   a "Developer ID Application: ..." identity. Without it the build is
#                        ad-hoc signed and macOS will block it on other Macs.
#   CULL_NOTARY_PROFILE  a notarytool keychain profile (xcrun notarytool store-credentials).
#                        With it the zip is notarised and the ticket stapled to the app.
#   CULL_NOTARY_APPLE_ID, CULL_NOTARY_PASSWORD, CULL_NOTARY_TEAM
#                        the same, for a machine with no keychain profile (the release workflow):
#                        an Apple ID, its app-specific password and the team ID.
set -euo pipefail
cd "$(dirname "$0")/.."

CULL_BUILD_FLAGS=${CULL_BUILD_FLAGS:---arch arm64 --arch x86_64} ./scripts/bundle.sh
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" build/Cull.app/Contents/Info.plist)
zip="build/Cull.zip"
rm -f "$zip"
ditto -c -k --keepParent build/Cull.app "$zip"

notary=()
if [ -n "${CULL_NOTARY_PROFILE:-}" ]; then
    notary=(--keychain-profile "$CULL_NOTARY_PROFILE")
elif [ -n "${CULL_NOTARY_APPLE_ID:-}" ]; then
    notary=(--apple-id "$CULL_NOTARY_APPLE_ID" --password "${CULL_NOTARY_PASSWORD:?}" --team-id "${CULL_NOTARY_TEAM:?}")
fi
if [ ${#notary[@]} -gt 0 ]; then
    [ -n "${CULL_SIGN_IDENTITY:-}" ] || { echo "Notarising needs CULL_SIGN_IDENTITY too." >&2; exit 1; }
    xcrun notarytool submit "$zip" "${notary[@]}" --wait
    xcrun stapler staple build/Cull.app
    rm -f "$zip"
    ditto -c -k --keepParent build/Cull.app "$zip"
fi
# The checksum the installer checks the download against.
(cd build && shasum -a 256 Cull.zip > Cull.zip.sha256)
echo "Wrote $zip, version $version, $(du -h "$zip" | cut -f1 | tr -d ' '), for $(lipo -archs build/Cull.app/Contents/MacOS/Cull)"
