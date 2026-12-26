#!/usr/bin/env bash
# Build a device application for re-signing in Sideloadly. No Apple account or profile needed here.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:-$PWD/.artifacts/iphone}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/NikonPhoto.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
xcodebuild -project ios/NikonPhoto.xcodeproj -scheme NikonPhoto \
    -configuration Release -destination 'generic/platform=iOS' \
    -derivedDataPath "$work/DerivedData" \
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) CAMERA_TRIAL' \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    build

app="$work/DerivedData/Build/Products/Release-iphoneos/NikonPhoto.app"
info="$app/Info.plist"
plutil -lint "$info"
read_key() { /usr/libexec/PlistBuddy -c "Print :$1" "$info"; }
[[ "$(read_key CFBundlePackageType)" == APPL ]]
[[ "$(read_key CFBundleSupportedPlatforms:0)" == iPhoneOS ]]
[[ "$(read_key UIDeviceFamily:0)" == 1 ]]
[[ "$(read_key MinimumOSVersion)" == 18.0 ]]
binary="$app/$(read_key CFBundleExecutable)"
test -x "$binary"
xcrun lipo "$binary" -verify_arch arm64
xcrun vtool -show-build "$binary"
test ! -e "$app/embedded.mobileprovision"
for language in en zh-Hans; do
    plutil -lint "$app/$language.lproj/Localizable.strings" "$app/$language.lproj/InfoPlist.strings"
done

name="NikonPhoto-$(read_key CFBundleShortVersionString)-$(read_key CFBundleVersion)-unsigned.ipa"
if [[ -e "$out/$name" ]]; then
    echo "Choose an empty output directory to preserve the existing $name" >&2
    exit 1
fi
mkdir "$work/Payload"
ditto --norsrc "$app" "$work/Payload/NikonPhoto.app"
ditto -c -k --norsrc --keepParent "$work/Payload" "$out/$name"
unzip -tq "$out/$name"
(cd "$out" && shasum -a 256 "$name" | tee "$name.sha256")
