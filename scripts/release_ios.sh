#!/usr/bin/env bash
# Builds the iPhone and iPad app and uploads it to App Store Connect (TestFlight, then App Store).
#
# Usage:
#   scripts/release_ios.sh <version> [build-number]      e.g. scripts/release_ios.sh 1.0.0 12
#
# Requirements (see docs/RELEASE.md):
#   - paid Apple Developer Program membership, the app created in App Store Connect
#   - DEVELOPMENT_TEAM and PROJECTS_BUNDLE_ID, from Config/Local.xcconfig or the environment
#   - locally: your account in Xcode › Settings › Accounts; in CI: an App Store Connect API key
#       ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID
#
# The build number must grow with every upload of the same version.
# Optional: PROJECTS_CLOUD_SYNC=NO builds without iCloud sync; OUT=<dir> changes the output folder.
set -euo pipefail

VERSION="${1:?Usage: scripts/release_ios.sh <version> [build-number]}"
BUILD="${2:-$(date +%Y%m%d%H%M)}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$ROOT/build/release-ios}"
SYNC="${PROJECTS_CLOUD_SYNC:-YES}"
ARCHIVE="$OUT/Projects.xcarchive"

settings=(MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" PROJECTS_CLOUD_SYNC="$SYNC")
[[ -n "${DEVELOPMENT_TEAM:-}" ]] && settings+=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM")
[[ -n "${PROJECTS_BUNDLE_ID:-}" ]] && settings+=(PROJECTS_BUNDLE_ID="$PROJECTS_BUNDLE_ID")

auth=()
if [[ -n "${ASC_KEY_PATH:-}" ]]; then
    auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

TEAM="$(xcodebuild -showBuildSettings -project "$ROOT/Projects.xcodeproj" -scheme Projects \
    -destination 'generic/platform=iOS' "${settings[@]}" 2>/dev/null \
    | awk -F' = ' '$1 ~ /^ *DEVELOPMENT_TEAM$/ { print $2; exit }')"
if [[ -z "$TEAM" ]]; then
    echo "error: no DEVELOPMENT_TEAM (Config/Local.xcconfig or environment)" >&2
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"

echo "▸ Archiving Projects $VERSION ($BUILD) for iOS, iCloud sync: $SYNC"
xcodebuild archive -project "$ROOT/Projects.xcodeproj" -scheme Projects -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} "${settings[@]}"

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>destination</key>
    <string>upload</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>teamID</key>
    <string>$TEAM</string>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
</dict>
</plist>
PLIST

echo "▸ Uploading to App Store Connect"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}
echo "✓ Uploaded. The build appears in App Store Connect › TestFlight after processing (about 15 minutes)."
