#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
. scripts/sdk.sh
lib=.build/libASPL
rev=633e0f70203edd87d320fc5a3cae901e1363aac5
mkdir -p .build
if [ ! -d "$lib/.git" ]; then
    git clone https://github.com/gavv/libASPL.git "$lib"
    git -C "$lib" checkout --detach "$rev"
fi
test "$(git -C "$lib" rev-parse HEAD)" = "$rev"
out=.build/FaderNestAudio.driver/Contents
mkdir -p "$out/MacOS" "$out/Resources"
cp Driver/Info.plist "$out/"
cp "$lib"/LICENSE* "$out/Resources/"
clang++ -std=c++20 -O2 -mmacosx-version-min=26.0 -bundle -I"$lib/include" -I"$lib/src" Driver/Driver.cpp "$lib"/src/*.cpp -framework CoreAudio -framework CoreFoundation -framework Foundation -o "$out/MacOS/FaderNestAudio"
codesign --force --options runtime -s "${APP_SIGN_IDENTITY:--}" .build/FaderNestAudio.driver
