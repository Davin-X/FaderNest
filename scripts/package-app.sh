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
pkgbuild "$@" --root .build/FaderNestAudio.driver --install-location /Library/Audio/Plug-Ins/HAL/FaderNestAudio.driver --ownership recommended --identifier com.fadernest.driver --version "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Driver/Info.plist)" .build/FaderNestAudio.pkg
# SwiftPM records the deployment target (14.0) as the SDK, and macOS then draws the app in its old style.
sdk_version=$(xcrun --sdk "${SDKROOT:-macosx}" --show-sdk-version)
swift build -c release --disable-automatic-resolution --triple arm64-apple-macosx14.0 --scratch-path .build/release-arm64 -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$sdk_version"
swift build -c release --disable-automatic-resolution --triple x86_64-apple-macosx14.0 --scratch-path .build/release-x86_64 -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$sdk_version"
# SwiftPM scratch layouts differ by toolchain; check the product locations in order.
bin_path() {
    for candidate in \
        "$1/out/Products/Release/FaderNest" \
        "$1"/*-apple-macosx*/release/FaderNest \
        "$1/release/FaderNest"; do
        if [ -f "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    echo "FaderNest binary not found under $1" >&2
    return 1
}
arm64_bin=$(bin_path .build/release-arm64)
x86_64_bin=$(bin_path .build/release-x86_64)
test -n "$arm64_bin" && test -n "$x86_64_bin"
file "$arm64_bin" | grep -q 'executable arm64'
file "$x86_64_bin" | grep -q 'executable x86_64'
mkdir -p "$app/Contents/MacOS"
sh scripts/build-icon.sh
mkdir -p "$app/Contents/Resources"
cp .build/FaderNest.icns "$app/Contents/Resources/"
cp LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"
lipo -create \
    "$arm64_bin" \
    "$x86_64_bin" \
    -output "$app/Contents/MacOS/FaderNest"
vtool -show-build "$app/Contents/MacOS/FaderNest" | grep -q "sdk $sdk_version"
codesign --force --options runtime --entitlements Resources/FaderNest.entitlements --sign "${APP_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
codesign -d --entitlements - --xml "$app" > .build/signed-entitlements.plist
/usr/libexec/PlistBuddy -c "Print :com.apple.security.device.audio-input" .build/signed-entitlements.plist | grep -qx true
printf 'Built %s\n' "$app"
