#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
icons=.build/FaderNest.iconset
mkdir -p "$icons"
for size in 16 32 128 256 512; do
    name="$icons/icon_${size}x${size}"
    sips -z "$size" "$size" Resources/FaderNest.png --out "$name.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Resources/FaderNest.png --out "$name@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o .build/FaderNest.icns
