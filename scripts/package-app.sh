#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
. scripts/sdk.sh
app="${APP_BUNDLE_PATH:-FaderNest.app}"
sh scripts/build-driver.sh
set --
if [ -n "${INSTALLER_SIGN_IDENTITY:-}" ]; then
    : "${APP_SIGN_IDENTITY:?Set APP_SIGN_IDENTITY to sign the driver and app}"
    set -- --sign "$INSTALLER_SIGN_IDENTITY"
fi
pkgbuild "$@" --root .build/FaderNestAudio.driver --install-location /Library/Audio/Plug-Ins/HAL/FaderNestAudio.driver --ownership recommended --identifier com.fadernest.driver --version 1 .build/FaderNestAudio.pkg
arm64_bin=$(swift build -c release --disable-automatic-resolution --triple arm64-apple-macosx14.0 --scratch-path .build/release-arm64 --show-bin-path)
x86_64_bin=$(swift build -c release --disable-automatic-resolution --triple x86_64-apple-macosx14.0 --scratch-path .build/release-x86_64 --show-bin-path)
mkdir -p "$app/Contents/MacOS"
sh scripts/build-icon.sh
mkdir -p "$app/Contents/Resources"
cp .build/FaderNest.icns "$app/Contents/Resources/"
cp LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"
lipo -create \
    "$arm64_bin/FaderNest" \
    "$x86_64_bin/FaderNest" \
    -output "$app/Contents/MacOS/FaderNest"
codesign --force --options runtime --entitlements Resources/FaderNest.entitlements --sign "${APP_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
codesign -d --entitlements - --xml "$app" > .build/signed-entitlements.plist
/usr/libexec/PlistBuddy -c "Print :com.apple.security.device.audio-input" .build/signed-entitlements.plist | grep -qx true
printf 'Built %s\n' "$app"
