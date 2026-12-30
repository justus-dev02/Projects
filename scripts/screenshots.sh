#!/usr/bin/env bash
# Takes the App Store screenshots with sample data, in English and German.
#
# Usage:
#   scripts/screenshots.sh <iphone|ipad|mac>       (the Mac run controls the mouse for a minute)
#
# Output: build/screenshots/<device>/<en|de>/*.png, in sizes App Store Connect accepts:
# iPhone 6.9" 1320 × 2868, iPad 13" 2064 × 2752, Mac 2880 × 1800.
# IPHONE and IPAD choose other simulators, DERIVED_DATA the folder for the build.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVICE="${1:?Usage: scripts/screenshots.sh <iphone|ipad|mac>}"
OUT="$ROOT/build/screenshots/$DEVICE"
TEST=ProjectsUITests/ScreenshotTests
case "$DEVICE" in
    iphone) SIMULATOR="${IPHONE:-iPhone 17 Pro Max}"; SIZE=1320x2868 ;;
    ipad) SIMULATOR="${IPAD:-iPad Pro 13-inch (M5)}"; SIZE=2064x2752 ;;
    mac) SIMULATOR=""; SIZE=2880x1800; TEST=ProjectsUITests/MacScreenshotTests ;;
    *) echo "unknown device: $DEVICE" >&2; exit 1 ;;
esac

WORK="$(mktemp -d)"
trap '[[ $? == 0 ]] && rm -rf "$WORK" || echo "Test results: $WORK" >&2' EXIT
if [[ -n "$SIMULATOR" ]]; then
    # The identifier, because several runtimes can have a simulator of the same name.
    SIMULATOR="$(xcrun simctl list devices available --json | /usr/bin/python3 -c '
import json, re, sys
found = [(tuple(map(int, re.findall(r"\d+", runtime))), device["udid"])
         for runtime, devices in json.load(sys.stdin)["devices"].items() if ".iOS-" in runtime
         for device in devices if device["name"] == sys.argv[1]]
print(max(found)[1] if found else "")' "$SIMULATOR")"
    [[ -n "$SIMULATOR" ]] || { echo "error: no such simulator" >&2; exit 1; }
    DESTINATION="platform=iOS Simulator,id=$SIMULATOR"
    xcrun simctl boot "$SIMULATOR" 2>/dev/null || true
    xcrun simctl bootstatus "$SIMULATOR" >/dev/null
    xcrun simctl status_bar "$SIMULATOR" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
else
    DESTINATION="platform=macOS"
fi

for language in en de; do
    [[ $language == en ]] && configuration=English || configuration=German
    TEST_RUNNER_PROJECTS_SCREENSHOTS=1 xcodebuild test -project "$ROOT/Projects.xcodeproj" -scheme Projects \
        -destination "$DESTINATION" -derivedDataPath "${DERIVED_DATA:-$WORK/DerivedData}" \
        -only-testing:"$TEST" -only-test-configuration "$configuration" \
        -resultBundlePath "$WORK/$language.xcresult" -quiet
    xcrun xcresulttool export attachments --path "$WORK/$language.xcresult" --output-path "$WORK/$language" >/dev/null
    rm -rf "${OUT:?}/$language"
    mkdir -p "$OUT/$language"
    # The manifest maps the exported files to the names given in the test ("01-Today_0_<UUID>.png").
    /usr/bin/python3 - "$WORK/$language" "$OUT/$language" <<'PY'
import json, re, shutil, sys
from pathlib import Path
source, target = map(Path, sys.argv[1:])
for test in json.loads((source / "manifest.json").read_text()):
    for item in test["attachments"]:
        name = re.match(r"(\d\d\w?-[\w-]+?)_\d+_", item["suggestedHumanReadableName"])
        if name:
            shutil.copy(source / item["exportedFileName"], target / f"{name[1]}.png")
PY
    for file in "$OUT/$language"/*.png; do
        if [[ "$DEVICE" == mac ]]; then
            sips --resampleHeightWidthMax 2640 "$file" >/dev/null
            height="$(sips -g pixelHeight "$file" | awk '/pixelHeight/ { print $2 }')"
            if (( height > 1680 )); then sips --resampleHeight 1680 "$file" >/dev/null; fi
            sips --padToHeightWidth 1800 2880 --padColor DDE3F5 "$file" >/dev/null
        fi
        size="$(sips -g pixelWidth -g pixelHeight "$file" | awk '/pixel/ { printf "%s%s", sep, $2; sep = "x" }')"
        [[ "$size" == "$SIZE" ]] || { echo "error: $file is $size, expected $SIZE" >&2; exit 1; }
    done
done
if [[ -n "$SIMULATOR" ]]; then xcrun simctl status_bar "$SIMULATOR" clear; fi
echo "✓ $OUT"
