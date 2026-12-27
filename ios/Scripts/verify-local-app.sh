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
status=0
xcodebuild "${args[@]}" -parallel-testing-enabled NO -only-testing:NikonPhotoUITests/LaunchTests/testExportAfterThicknessDragUsesUpdatedCanvas -only-testing:NikonPhotoUITests/LaunchTests/testPhotoCornerControlsUndoResetAndExport test || status=$?
xcrun simctl spawn "$id" log show --last 5m --style compact --predicate 'process == "NikonPhoto" AND eventMessage CONTAINS "PREVIEW_TRACE"' | head -n 160
exit "$status"
# Public test inputs stay on the runner, outside all synchronized production groups.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    export NIKON_TRIAL_SAMPLES="$RUNNER_TEMP/nikon-trial-samples"
    mkdir -p "$NIKON_TRIAL_SAMPLES"
    fetch_sample() {
        local destination="$NIKON_TRIAL_SAMPLES/$1"
        if curl --silent --show-error --fail --location --proto '=https' --max-time 35 --retry 1 --max-filesize 30000000 "$2" -o "$destination.partial"; then
            echo "$3  $destination.partial" | shasum -a 256 -c -
            mv "$destination.partial" "$destination"
        else
            echo "::warning::Public sample $1 unavailable. Record as untested."
        fi
    }
    # raw.pixls.us catalogue, Nikon Z50_2 DX (CC0), 2025-04-28.
    fetch_sample lossless.NEF 'https://raw.pixls.us/getfile.php/7762/nice/Nikon%20-%20Z50_2%20-%208bit%20compressed%20(3%3A2).NEF' a3314a026524396e603b461afc4fe61a8a5a3958232f3687bb1c8eca0dcbed93
    fetch_sample he-star.NEF 'https://raw.pixls.us/getfile.php/7763/nice/Nikon%20-%20Z50_2%20-%208bit%20compressed%20(3%3A2).NEF' 0add1dad5776669a4896640de31b128032f893e13418f6569da7a4744a05ed42
    fetch_sample he.NEF 'https://raw.pixls.us/getfile.php/7764/nice/Nikon%20-%20Z50_2%20-%208bit%20compressed%20(3%3A2).NEF' 71c12d398e6f5a01e0e32c2211c40cafdb29e85ba1e17c4f65e7a4e958754c54
    # Independent NX Studio files from ssssota/nikon-flexible-color-picture-control (MIT).
    controls='https://raw.githubusercontent.com/ssssota/nikon-flexible-color-picture-control/main/samples'
    fetch_sample vanilla.NP3 "$controls/vanilla.NP3" 1199d1e5ca7a1d0b39273e70be05d590ce1ee9fb6378f12e73aa91320d064483
    fetch_sample tonecurve-noop.NP3 "$controls/tonecurve-noop.NP3" 0ac44780b31751d8f4265bfff988df4ed5320086f0c3a540948fdaf8b6982987
    swift test --package-path ios/Packages/PhotoCore --filter independentCameraSamples
    # Include the same checked bytes only in the simulator's hosted test target.
    for sample in lossless he-star he; do
        if [[ -f "$NIKON_TRIAL_SAMPLES/$sample.NEF" ]]; then
            cp "$NIKON_TRIAL_SAMPLES/$sample.NEF" "ios/NikonPhotoTests/$sample-sample.dat"
        fi
    done
fi
plutil -convert json -o "$RUNNER_TEMP/native.json" ios/NikonPhoto.xcodeproj/project.pbxproj
swift package --package-path ios/Packages/PhotoCore describe --type json > "$RUNNER_TEMP/core.json"
python3 ios/Scripts/check_project.py "$RUNNER_TEMP/native.json" "$RUNNER_TEMP/core.json"
xcodebuild "${args[@]}" build
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" "$derived/Build/Products/Debug-iphonesimulator/NikonPhoto.app"
for screen in home import recipes studio corners rounded-blur aligned gallery templates library brands blur instant film export text icons batch projects exports batch-result recovery review camera cloud; do
  args_screen=("show-$screen")
  if [[ "$screen" == batch-result ]]; then args_screen+=(show-batch); fi
  if [[ "$screen" == rounded-blur ]]; then args_screen+=(show-blur show-corners); fi
  xcrun simctl launch --terminate-running-process "$id" com.example.NikonPhoto -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN "${args_screen[@]}"
  sleep 5
  xcrun simctl io "$id" screenshot "$out/$screen.png"
done
# Exercise the real add-only PhotoKit path with the demo projects on the disposable simulator.
xcrun simctl privacy "$id" grant photos-add com.example.NikonPhoto
xcrun simctl launch --terminate-running-process "$id" com.example.NikonPhoto -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN show-exports show-exports-album
sleep 8
xcrun simctl io "$id" screenshot "$out/exports-album.png"
xcrun simctl launch --terminate-running-process "$id" com.example.NikonPhoto -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN show-collection
proofs="$(xcrun simctl get_app_container "$id" com.example.NikonPhoto data)/tmp/FrameProofs"
for attempt in {1..60}; do
    if [[ -f "$proofs/complete" ]]; then break; fi
    sleep 1
done
test -f "$proofs/complete"
mkdir -p "$out/frames"
cp "$proofs"/*.jpg "$out/frames/"
test "$(find "$out/frames" -name '*.jpg' | wc -l | tr -d ' ')" = 64
echo "Verified 64 simulator renders"
xcrun simctl uninstall "$id" com.example.NikonPhoto
xcodebuild "${args[@]}" -parallel-testing-enabled NO -only-testing:NikonPhotoTests -only-testing:NikonPhotoUITests test
