#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
sh scripts/build-driver.sh
set --
if [ -n "${INSTALLER_SIGN_IDENTITY:-}" ]; then
    : "${APP_SIGN_IDENTITY:?Set APP_SIGN_IDENTITY to sign the driver and app}"
    set -- --sign "$INSTALLER_SIGN_IDENTITY"
fi
pkgbuild "$@" --root .build/FaderNestAudio.driver --install-location /Library/Audio/Plug-Ins/HAL/FaderNestAudio.driver --ownership recommended --identifier com.fadernest.driver --version 1 .build/FaderNestAudio.pkg
swift build -c release
mkdir -p FaderNest.app/Contents/MacOS
sh scripts/build-icon.sh
mkdir -p FaderNest.app/Contents/Resources
cp .build/FaderNest.icns FaderNest.app/Contents/Resources/
cp Resources/Info.plist FaderNest.app/Contents/Info.plist
bin_dir="$(swift build -c release --show-bin-path)"
cp "$bin_dir/FaderNest" FaderNest.app/Contents/MacOS/FaderNest
codesign --force --options runtime --sign "${APP_SIGN_IDENTITY:--}" FaderNest.app
printf 'Built %s\n' "$PWD/FaderNest.app"
