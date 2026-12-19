# Development and release checks

## Components

- SwiftUI shares one ControlModel between the main window, Settings and the menu bar. CoreAudio listeners coalesce output and volume changes over 30 ms. Display writes are delayed 120 ms and superseded when a new value arrives.
- DisplayHardwareController serializes hardware requests. MacBrightnessKit handles backlight control. The separate speaker controller matches EDID and validates VCP 0x62 responses. Identical monitors with matching vendor and product IDs remain ambiguous.
- Driver/Driver.cpp uses libASPL to expose stereo output, volume, mute and a loopback input. The physical format is signed 16-bit PCM at 48 kHz. A timestamped ring delays delivery by 4096 frames (about 85 ms) before device buffering.
- Sources/AudioBridge creates a private aggregate with the HDMI device as clock source and drift compensation on the virtual device. Only the first output receives the loopback input. The bridge waits for matching stereo buffers before changing the default output.
- The system input permission covers audio input. The app uses the virtual input for playback and has no audio file writer. Update checks contact GitHub only on request.

## Reproducing a build

Use the package manifest and Package.resolved. Run `./scripts/test.sh` and `./scripts/package-app.sh` from the checkout root. The script builds for the host architecture. If the installed SDK and compiler disagree, set SDKROOT to a compatible installed macOS SDK. The packaging script pins libASPL by commit and includes its licenses in the driver.

## Before distribution

- Run unit tests, check the packaged plist and verify app and driver signatures. Inspect the package payload and the driver factory symbol.
- Install on a clean Mac and verify permission denial, permission recovery, HDMI selection, mute, volume, and default-device restoration. Confirm the actual sound at the monitor.
- Test close, Cancel, Keep in Menu Bar, Show in Dock, and Quit Completely while playing audio. Check hot unplug, sleep, wake, and forced exit. A crash may require manually reselecting an output.
- Check a second monitor, identical displays, DDC/CI off, software dimming and color restoration. Review use of private IOAVService APIs on each supported OS.
- Replace development signatures with stable Developer ID Application signing, sign the installer with Developer ID Installer, notarize and staple. Verify Gatekeeper acceptance on a separate Mac. Local ad hoc signing can invalidate privacy approvals between builds.
- Confirm version/build numbers, dependency notices and release notes. No build or test command publishes a release.

## Local verification

The test script runs Swift tests and a standalone C++ test of the driver's frame ring. The ring delays playback by 4,096 frames (about 85 ms at 48 kHz). Measure end-to-end latency and dropouts on hardware before tuning that delay.

Packaging defaults to ad hoc signatures and an unsigned installer. Set APP_SIGN_IDENTITY and INSTALLER_SIGN_IDENTITY to the respective Developer ID Application and Installer identities for signed builds. Packaging does not submit for notarization or publish a release.

Before distribution, test denying the microphone prompt and changing outputs during the prompt. Verify F10 through F12 in both windows and menu bar mode. Exercise unplug, sleep, format changes and 30 minutes of playback. Check that switching outputs manually is respected. Verify both close choices, logout without an alert, and VoiceOver navigation with three displays.
