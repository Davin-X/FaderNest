#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
    preview) unset APP_SIGN_IDENTITY INSTALLER_SIGN_IDENTITY ;;
    distribution)
        : "${APP_SIGN_IDENTITY:?Developer ID Application identity required}"
        : "${INSTALLER_SIGN_IDENTITY:?Developer ID Installer identity required}"
        : "${NOTARY_PROFILE:?notarytool keychain profile required}" ;;
    *) echo "Usage: $0 preview|distribution" >&2; exit 2 ;;
esac

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
driver=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Driver/Info.plist)
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/$1-XXXXXX")
app="$stage/FaderNest.app"
pkg="$stage/FaderNestAudio-v$driver.pkg"
zip="$stage/FaderNest-v$version-universal.zip"
APP_BUNDLE_PATH="$app" ./scripts/package-app.sh
cp .build/FaderNestAudio.pkg "$pkg"
codesign --verify --strict .build/FaderNestAudio.driver
nm -gU .build/FaderNestAudio.driver/Contents/MacOS/FaderNestAudio | grep -q ' _FaderNestFactory$'
pkgutil --payload-files "$pkg" | grep -qx './Contents/MacOS/FaderNestAudio'
test "$(lipo -archs "$app/Contents/MacOS/FaderNest")" = "x86_64 arm64"
test "$(lipo -archs .build/FaderNestAudio.driver/Contents/MacOS/FaderNestAudio)" = "x86_64 arm64"
ditto -c -k --keepParent "$app" "$zip"
if [ "$1" = distribution ]; then
    pkgutil --check-signature "$pkg"
    for artifact in "$zip" "$pkg"; do
        xcrun notarytool submit "$artifact" --keychain-profile "$NOTARY_PROFILE" --wait
    done
    for artifact in "$app" "$pkg"; do
        xcrun stapler staple "$artifact"
        xcrun stapler validate "$artifact"
    done
    spctl --assess --type execute --verbose "$app"
    spctl --assess --type install --verbose "$pkg"
    ditto -c -k --keepParent "$app" "$stage/stapled.zip"
    mv "$stage/stapled.zip" "$zip"
fi
cd "$stage"
shasum -a 256 ./*.zip ./*.pkg > SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt
echo "$1 artifacts in $stage"
