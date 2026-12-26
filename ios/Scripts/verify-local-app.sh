#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$RUNNER_TEMP/screens"
derived="$RUNNER_TEMP/local-sim"
mkdir -p "$out"
id=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
ds=json.load(sys.stdin)["devices"]
phones=[d for os,items in ds.items() if "iOS" in os for d in items if "iPhone" in d["name"]]
for label in ["iPhone 15 Pro","iPhone 16 Pro","iPhone 17 Pro","iPhone"]:
 for d in phones:
  if d["name"]==label or label=="iPhone":
   print(d["name"],file=sys.stderr)
   print(d["udid"]);sys.exit()
sys.exit(1)')
# Prefer the target device even when the runner only provisions newer phones.
if preferred=$(xcrun simctl create "NikonPhoto iPhone 15 Pro" com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro); then
    id="$preferred"
fi
xcrun simctl boot "$id" || true
args=(-project ios/NikonPhoto.xcodeproj -scheme NikonPhoto -configuration Debug -destination "platform=iOS Simulator,id=$id" -derivedDataPath "$derived")
xcodebuild -list -project ios/NikonPhoto.xcodeproj
plutil -convert json -o "$RUNNER_TEMP/native.json" ios/NikonPhoto.xcodeproj/project.pbxproj
swift package --package-path ios/Packages/PhotoCore describe --type json > "$RUNNER_TEMP/core.json"
python3 ios/Scripts/check_project.py "$RUNNER_TEMP/native.json" "$RUNNER_TEMP/core.json"
xcodebuild "${args[@]}" build
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" "$derived/Build/Products/Debug-iphonesimulator/NikonPhoto.app"
for screen in home import recipes studio gallery templates export text icons batch recovery review camera cloud; do
  xcrun simctl launch --terminate-running-process "$id" com.example.NikonPhoto -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN "show-$screen"
  sleep 5
  xcrun simctl io "$id" screenshot "$out/$screen.png"
done
xcrun simctl uninstall "$id" com.example.NikonPhoto
xcodebuild "${args[@]}" -parallel-testing-enabled NO -only-testing:NikonPhotoTests -only-testing:NikonPhotoUITests test
