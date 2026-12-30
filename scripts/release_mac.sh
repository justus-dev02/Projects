#!/usr/bin/env bash
# Builds the Mac app for distribution outside the Mac App Store (like Stats): signed with
# Developer ID, notarized by Apple, packaged as a DMG for GitHub Releases.
#
# Usage:
#   scripts/release_mac.sh <version> [build-number]      e.g. scripts/release_mac.sh 1.0.0
#
# Requirements (see docs/RELEASE.md):
#   - a "Developer ID Application" certificate in the keychain (paid Apple Developer Program)
#   - DEVELOPMENT_TEAM and PROJECTS_BUNDLE_ID, from Config/Local.xcconfig or the environment
#   - notarization credentials, either
#       NOTARY_PROFILE  a keychain profile created once with `xcrun notarytool store-credentials`
#     or an App Store Connect API key (CI):
#       ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID
#
# Optional: PROJECTS_CLOUD_SYNC=NO builds without iCloud sync; OUT=<dir> changes the output folder.
# Output: $OUT/Projects-<version>.dmg and its SHA-256 checksum.
set -euo pipefail

VERSION="${1:?Usage: scripts/release_mac.sh <version> [build-number]}"
BUILD="${2:-$(date +%Y%m%d%H%M)}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$ROOT/build/release-mac}"
SYNC="${PROJECTS_CLOUD_SYNC:-YES}"
IDENTITY="${DEVELOPER_ID_IDENTITY:-Developer ID Application}"
ARCHIVE="$OUT/Projects.xcarchive"
EXPORT="$OUT/export"
APP="$EXPORT/Projects.app"
DMG="$OUT/Projects-$VERSION.dmg"

settings=(MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" PROJECTS_CLOUD_SYNC="$SYNC")
[[ -n "${DEVELOPMENT_TEAM:-}" ]] && settings+=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM")
[[ -n "${PROJECTS_BUNDLE_ID:-}" ]] && settings+=(PROJECTS_BUNDLE_ID="$PROJECTS_BUNDLE_ID")

# xcodebuild signs in to the developer account with the API key in CI, with Xcode's account locally.
auth=()
if [[ -n "${ASC_KEY_PATH:-}" ]]; then
    auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    notary=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${ASC_KEY_PATH:-}" ]]; then
    notary=(--key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
else
    echo "error: set NOTARY_PROFILE or ASC_KEY_PATH/ASC_KEY_ID/ASC_ISSUER_ID for notarization" >&2
    exit 1
fi

TEAM="$(xcodebuild -showBuildSettings -project "$ROOT/Projects.xcodeproj" -scheme Projects \
    -destination 'generic/platform=macOS' "${settings[@]}" 2>/dev/null \
    | awk -F' = ' '$1 ~ /^ *DEVELOPMENT_TEAM$/ { print $2; exit }')"
if [[ -z "$TEAM" ]]; then
    echo "error: no DEVELOPMENT_TEAM (Config/Local.xcconfig or environment)" >&2
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"

echo "▸ Archiving Projects $VERSION ($BUILD), iCloud sync: $SYNC"
xcodebuild archive -project "$ROOT/Projects.xcodeproj" -scheme Projects -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} "${settings[@]}"

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>developer-id</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>teamID</key>
    <string>$TEAM</string>
</dict>
</plist>
PLIST

echo "▸ Exporting with Developer ID"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}

# A Developer ID build must talk to the production CloudKit environment and push service;
# otherwise sync silently uses the development database, which users never see.
if [[ "$SYNC" == YES ]]; then
    codesign -d --entitlements - --xml "$APP" 2>/dev/null > "$OUT/entitlements.plist"
    for key in com.apple.developer.icloud-container-environment com.apple.developer.aps-environment; do
        value="$(/usr/libexec/PlistBuddy -c "Print :$key" "$OUT/entitlements.plist" 2>/dev/null || true)"
        if [[ "$(echo "$value" | tr '[:upper:]' '[:lower:]')" != production ]]; then
            echo "error: $key is '${value:-missing}', expected Production (see docs/RELEASE.md)" >&2
            exit 1
        fi
    done
fi

echo "▸ Creating $DMG"
STAGE="$OUT/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Projects $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
codesign --sign "$IDENTITY" --timestamp "$DMG"

echo "▸ Notarizing (takes a few minutes)"
xcrun notarytool submit "$DMG" "${notary[@]}" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

(cd "$OUT" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "✓ $DMG"
cat "$DMG.sha256"
