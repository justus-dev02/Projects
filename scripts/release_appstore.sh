#!/usr/bin/env bash
# Builds the app for the App Store (iPhone and iPad, or Mac) and uploads it to App Store Connect
# (TestFlight, then App Store).
#
# Usage:
#   scripts/release_appstore.sh <ios|mac> <version> [build-number]
#   e.g. scripts/release_appstore.sh ios 1.0.0 12
#
# Requirements (see docs/RELEASE.md):
#   - paid Apple Developer Program membership, the app created in App Store Connect
#   - DEVELOPMENT_TEAM and PROJECTS_BUNDLE_ID, from Config/Local.xcconfig or the environment
#   - locally: your account in Xcode › Settings › Accounts; in CI: an App Store Connect API key
#       ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID
#
# The build number must grow with every upload of the same version and platform.
# Optional: UPLOAD=NO only exports the signed package, to check it before uploading;
# PROJECTS_CLOUD_SYNC=NO builds without iCloud sync; OUT=<dir> changes the output folder.
set -euo pipefail

USAGE="Usage: scripts/release_appstore.sh <ios|mac> <version> [build-number]"
case "${1:?$USAGE}" in
    ios) PLATFORM=iOS ;;
    mac) PLATFORM=macOS ;;
    *) echo "$USAGE" >&2; exit 1 ;;
esac
VERSION="${2:?$USAGE}"
BUILD="${3:-$(date +%Y%m%d%H%M)}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$ROOT/build/release-appstore-$1}"
SYNC="${PROJECTS_CLOUD_SYNC:-YES}"
DESTINATION="$([[ "${UPLOAD:-YES}" == YES ]] && echo upload || echo export)"
ARCHIVE="$OUT/Projects.xcarchive"

settings=(MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" PROJECTS_CLOUD_SYNC="$SYNC")
[[ -n "${DEVELOPMENT_TEAM:-}" ]] && settings+=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM")
[[ -n "${PROJECTS_BUNDLE_ID:-}" ]] && settings+=(PROJECTS_BUNDLE_ID="$PROJECTS_BUNDLE_ID")

auth=()
if [[ -n "${ASC_KEY_PATH:-}" ]]; then
    auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

TEAM="$(xcodebuild -showBuildSettings -project "$ROOT/Projects.xcodeproj" -scheme Projects \
    -destination "generic/platform=$PLATFORM" "${settings[@]}" 2>/dev/null \
    | awk -F' = ' '$1 ~ /^ *DEVELOPMENT_TEAM$/ { print $2; exit }')"
if [[ -z "$TEAM" ]]; then
    echo "error: no DEVELOPMENT_TEAM (Config/Local.xcconfig or environment)" >&2
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"

echo "▸ Archiving Projects $VERSION ($BUILD) for $PLATFORM, iCloud sync: $SYNC"
xcodebuild archive -project "$ROOT/Projects.xcodeproj" -scheme Projects -configuration Release \
    -destination "generic/platform=$PLATFORM" -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} "${settings[@]}"

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>destination</key>
    <string>$DESTINATION</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>teamID</key>
    <string>$TEAM</string>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
</dict>
</plist>
PLIST

echo "▸ Exporting for App Store Connect ($DESTINATION)"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}
if [[ "$DESTINATION" == export ]]; then
    echo "✓ $OUT/export (not uploaded)"
    exit 0
fi
echo "✓ Uploaded. The build appears in App Store Connect › TestFlight after processing (about 15 minutes)."
