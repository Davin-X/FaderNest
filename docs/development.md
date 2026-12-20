# Development and Release Checks

## Architecture

- **UI & state (`Sources/FaderNest/ControlModel.swift`, `ControlPanel.swift`, `Preferences.swift`, `FaderNestApp.swift`):** SwiftUI shares a single `@MainActor` `ControlModel` across the main window, Settings, and menu bar popover. CoreAudio property notifications (`defaultOutputDevice`, `volumeScalar`, `mute`) coalesce over 30 ms. Display slider writes debounce over 120 ms and use `DebounceRevision` tokens so stale async results never overwrite newer drags.
- **Display control (`DisplayHardwareController.swift`, `DDCMonitorVolumeController.swift`):** A dedicated serial `DispatchSerialQueue` actor owns hardware I/O. `MacBrightnessKit` provides main-thread display discovery (`allDisplays()`) and native `DisplayServices` control for built-in and Apple (`0x610`) displays. `DDCMonitorController` handles both external DDC/CI brightness (`0x10`) and speaker volume (`0x62`), matching monitors via 12-byte I2C EDID reads, rejecting ambiguous duplicate vendor/model pairs, caching `IOAVService` handles per display, and validating request/reply checksums (`DDCVolumeRequest`, `DDCVolumeReply`). Software dimming snapshots and scales each display’s `GammaTable` rather than resetting global ColorSync settings.
- **CoreAudio output (`AudioOutputControl.swift`):** Reads, observes, and writes `kAudioDevicePropertyVolumeScalar` across writable elements and native `kAudioDevicePropertyMute`, preserving stereo channel ratios and per-device `MuteMemory`.
- **Virtual HDMI driver (`Driver/Driver.cpp`, `Driver/FrameRing.hpp`):** Uses pinned `libASPL` to expose a stereo 48 kHz signed 16-bit PCM output with volume/mute controls and a loopback input (`com.fadernest.hdmi`). `FrameRing` is a lock-free epoch-tagged ring buffer delaying frames by 4,096 samples (~85 ms at 48 kHz) so gaps never replay stale audio.
- **Audio bridge (`Sources/AudioBridge/AudioBridge.m`, `PlaybackBridge` actor):** A serial executor owns all lifecycle calls (`FNStart`, `FNStop`, `FNHealthy`). `FNCompatible` requires HDMI or DisplayPort transport, 48 kHz float stereo, exactly one output stream, and zero input streams. `FNStart` creates a private aggregate device with the physical display as clock source and drift compensation on the virtual device, waits for healthy stereo callbacks, and then routes default output to the virtual device. The watchdog checks every two seconds. A stall keeps the virtual route for one retry. Ten healthy ticks replenish the retry budget. A disconnected display triggers built-in output fallback only if another output has not taken over.
- **Quit lifecycle (`FaderNestApp.swift`):** All user quit/close triggers (`×`, `⌘W`, `⌘Q`, **Quit…**, Dock Quit) route through `applicationShouldTerminate` with a re-entrancy guard. `NSWorkspace.willPowerOffNotification` bypasses the prompt during macOS logout, restart, or shutdown.
- **Compatibility:** The app and HDMI audio driver target macOS 14 and ship arm64 and x86_64 slices. MacBrightnessKit’s Apple silicon IOAVService DDC path is unavailable on Intel. External Intel monitor brightness and speaker controls therefore fall back or remain unavailable until a framebuffer I2C backend is implemented.
- **Privacy & network:** `Resources/FaderNest.entitlements` grants `com.apple.security.device.audio-input` under hardened runtime. The virtual input is used purely for real-time playback forwarding (no file recording). GitHub is contacted only when the user clicks **Check for Updates**.

## Building and Testing

Run tests and build artifacts from the repository root:

```sh
./scripts/test.sh
./scripts/package-app.sh
```

- `./scripts/test.sh` runs `swift test` (`Tests/FaderNestTests/ControlStateTests.swift`) and compiles/runs the standalone C++ ring-buffer test (`Tests/FrameRingTests.cpp`).
- `./scripts/build-driver.sh` clones `libASPL` at the pinned commit `633e0f70203edd87d320fc5a3cae901e1363aac5`, verifies `HEAD`, bundles its license files, builds `.build/FaderNestAudio.driver`, and signs it with hardened runtime.
- `./scripts/package-app.sh` builds the driver package (`.build/FaderNestAudio.pkg`), compiles `FaderNest` in release mode, generates `FaderNest.icns` from `Resources/FaderNest.png`, signs `FaderNest.app` with `Resources/FaderNest.entitlements` and hardened runtime, runs `codesign --verify --strict`, and asserts `com.apple.security.device.audio-input` is `true` in the signed entitlements.
- If the active Command Line Tools SDK disagrees with the installed compiler (e.g., missing `SwiftUIMacros`), pass `SDKROOT`:
  ```sh
  SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/test.sh
  SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/package-app.sh
  ```

### Signing for distribution

Packaging defaults to ad hoc signing (`-`) and an unsigned `.pkg`. For signed builds, set both identities:

```sh
export APP_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
export INSTALLER_SIGN_IDENTITY="Developer ID Installer: Your Name (TEAMID)"
./scripts/package-app.sh
```

The local packaging script does not publish or notarize. For a complete release candidate, start with a clean macOS 14 or later checkout and run `./scripts/test.sh`. CI uses Xcode 26.5 and compiles both universal architecture slices. With standalone Command Line Tools, the scripts prefer the installed macOS 26.5 SDK unless SDKROOT is set. Both app slices target macOS 14. The driver is built for arm64 and x86_64. Intel external-monitor DDC/CI is not implemented yet, so software dimming is the fallback there.

- Run `./scripts/release.sh preview` for local testing. It ignores signing identities and produces an ad hoc app and unsigned installer. Keep these artifacts private.
- For public distribution, export both identities above and set `NOTARY_PROFILE` to a previously configured notarytool Keychain profile. Run `./scripts/release.sh distribution` to sign, submit the app ZIP and installer to Apple, staple tickets, verify Gatekeeper acceptance and rebuild the ZIP with its stapled app.
- Both modes print a fresh directory under `.build/`. Verify the ZIP and optional PKG using `shasum -a 256 -c SHA256SUMS.txt` inside that directory. Only attach the distribution ZIP, PKG and checksum file after clean Mac testing. Use [the changelog](../CHANGELOG.md) for release notes. Scripts do not tag or publish a release.

### Publishing a release

The `Release` workflow (`.github/workflows/release.yml`) runs when a `v*` tag is pushed. It checks that the tag matches `Resources/Info.plist`, runs the tests, builds the universal app and driver, signs and notarizes them, verifies Gatekeeper, and creates a GitHub Release with `FaderNest-vX.Y.Z-universal.zip`, `FaderNestAudio-v<driver version>.pkg`, `SHA256SUMS.txt`, and the matching `CHANGELOG.md` section. Tags containing `-` (for example `v0.2.0-beta.1`) are marked pre-release.

Configure these repository secrets before the first tagged release:

- `APP_CERT_P12_BASE64`, `APP_CERT_PASSWORD`: base64 Developer ID Application certificate and its password.
- `INSTALLER_CERT_P12_BASE64`, `INSTALLER_CERT_PASSWORD`: base64 Developer ID Installer certificate and its password.
- `NOTARY_KEY_P8_BASE64`, `NOTARY_KEY_ID`: base64 App Store Connect API key and key ID.
- `NOTARY_ISSUER_ID`: API issuer ID for team keys; leave unset for individual keys.

To publish:

1. Confirm the checklist below and that the `v*` tag ruleset is active.
2. Tag the verified commit and push it (`git tag -a vX.Y.Z -m "vX.Y.Z" && git push origin vX.Y.Z`).
3. Watch the `Release` workflow. It publishes the GitHub Release and artifacts automatically.
4. Confirm the Website workflow deploys to GitHub Pages and **Settings → Check for Updates** reports "You’re up to date." on the downloaded build.

For a local dry run before tagging, use `./scripts/release.sh distribution` with both identities and `NOTARY_PROFILE` exported.

## Pre-Release Verification Checklist

- [ ] `./scripts/test.sh` passes (`swift test` and `FrameRingTests.cpp`).
- [ ] `FaderNest.app` and `FaderNestAudio.driver` pass `codesign --verify --strict`; inspect `.build/FaderNestAudio.pkg` payload and the `FaderNestFactory` symbol.
- [ ] Clean Mac install: verify Microphone denial/recovery, Accessibility prompt, HDMI selection, `F10`–`F12` mute/volume in both window and menu bar modes, and physical audio output.
- [ ] Change outputs while the Microphone prompt is open and verify a clear error message.
- [ ] Unplug while bridged. Confirm built-in fallback and preservation of an independently selected output. Verify a connected-device stall never bypasses software gain and stops after one retry. Exercise sleep/wake, sample-rate/format changes, manual output switching, and 30 minutes of continuous playback.
- [ ] Verify all exit paths: `×`, `⌘W` (with or without Caps Lock), `⌘Q`, **Quit…**, Dock Quit, **Keep in Menu Bar**, **Show in Dock**, **Cancel**, **Quit Completely**, and macOS logout without a modal alert. Confirm reopening from Finder or the Dock after **Keep in Menu Bar** restores the main window and Dock icon.
- [ ] Test multi-display setups: identical vendor/model displays, DDC/CI disabled, software dimming minimum (10%), `⌥⌘0` color-table restore, and VoiceOver navigation across three displays.
- [ ] Measure end-to-end latency and dropout behavior before tuning `FrameRing`'s 4,096-frame delay (~85 ms).
- [ ] Build and test on macOS 14 and 15, Apple silicon and Intel. Confirm brightness, output routing and HDMI audio. Intel monitor DDC currently falls back to software dimming.
- [ ] Confirm version/build numbers in `Resources/Info.plist`, `Driver/Info.plist`, `THIRD_PARTY_NOTICES.md`, and release notes.
- [ ] Confirm the Website workflow deploys, the release tag resolves, and a downloaded build reports "You’re up to date." from **Settings → Check for Updates**.
- [ ] Confirm the `Release` workflow finished and the GitHub Release has the app ZIP, driver PKG and `SHA256SUMS.txt` attached.
