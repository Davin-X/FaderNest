#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
. scripts/sdk.sh
swift test
temp="$(mktemp -d)"
trap 'rm -f "$temp/ring"; rmdir "$temp"' EXIT
clang++ -std=c++20 -O2 Tests/FrameRingTests.cpp -o "$temp/ring"
"$temp/ring"
