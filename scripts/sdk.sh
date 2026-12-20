# Respect explicit SDKs and Xcode toolchains. Standalone Command Line Tools
# may select a newer SDK whose SwiftUI macros are unavailable.
if [ -z "${SDKROOT:-}" ] && [ -z "${DEVELOPER_DIR:-}" ] &&
   [ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ] &&
   [ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
