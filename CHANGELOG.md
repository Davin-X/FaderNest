# FaderNest release notes

## Unreleased

- Add a contrast slider for external monitors that support it over DDC/CI (Apple silicon only).

## v0.2.0 — Per-display memory and open at login

For Apple silicon and Intel Macs running macOS 14 or later. App build 2. The optional FaderNestAudio driver is unchanged at 1.0 (build 1).

- Ask before quitting again after a logout, restart or shutdown is cancelled.
- Show "Update available" in the menu bar dropdown and main window when a newer release exists.
- Use the current macOS look, including rounded menu bar dropdown corners.
- Fix: software dimming stays applied after a monitor is unplugged and plugged back in, and is no longer dimmed twice.
- Fix: ⌥⌘0 (reset software dimming) is now remembered, so the screen does not darken again after a restart or replug.
- Fix: a monitor that is slow to answer after sleep or docking is retried, and is no longer dimmed on top of its backlight.
- Fix: "Stop HDMI volume" stays stopped after quitting.
- Fix: launching at login stays in the menu bar.
- Fix: clearer message when the login item needs approval, and the monitor volume slider returns to the last accepted level.
- Enable HDMI volume automatically at launch when your remembered display is already the sound output (needs the driver and Microphone access, and "Automatically reconnect HDMI audio" on).
- Add "Open FaderNest at login" in Settings.
- Show a hint when the pointer is over the buttons in the panel header.
- Fix: a failed update check no longer counts as that day's check.
- Remember brightness and monitor volume per display, and restore them when a monitor reconnects (for example after docking). Turn it off in Settings. Displays with the same vendor and model, and the built-in display, are not restored.

### Install

Requires macOS 14+ (Apple silicon or Intel).

1. Download `FaderNest-v0.2.0-universal.zip`, unzip it, and drag **FaderNest.app** to **Applications**.
2. Optional, for HDMI software volume: download `FaderNestAudio-v1.0.pkg` and install it.
3. This build is ad hoc signed and not notarized, so macOS blocks it on first launch. Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. If macOS says the app is damaged, run:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/FaderNest.app"
   ```
4. If macOS blocks the driver package, right-click it in Finder and choose **Open**, or run:
   ```sh
   xattr -d com.apple.quarantine FaderNestAudio-v1.0.pkg
   ```
5. To verify downloads, compare with `SHA256SUMS.txt` (`shasum -a 256 -c SHA256SUMS.txt`).

To update, quit FaderNest and replace the app. Updates are never installed automatically.

### Before installing

Brightness and native volume work without the driver. HDMI software volume requires administrator approval for the driver, Microphone access and a single stereo 48 kHz display stream with no input. Other apps with input access may capture the virtual mix. Choose the physical monitor for initial setup. Selecting FaderNest HDMI while the app is closed produces silence.

DDC/CI support varies by monitor and adapter. On Intel Macs, external-monitor hardware DDC/CI brightness and speaker volume are unavailable in this release, so unsupported displays use software dimming. Identical monitors may also use software dimming. Pause before stopping the bridge or quitting, since direct HDMI playback can be louder.

See the [setup and recovery guide](https://github.com/Davin-X/FaderNest/blob/main/docs/guide.md) for permissions and driver removal.

## v0.1.0 — Initial preview

For Apple silicon and Intel Macs running macOS 14 or later. The app and optional audio driver are universal binaries. App build 1. Optional FaderNestAudio driver 1.0 (build 1).

- Adjust built-in and external brightness from the window or menu bar. Link displays, mirror brightness keys and restore software dimming with ⌥⌘0.
- Control native output volume and supported DDC/CI monitor speakers.
- Use F10–F12 on compatible fixed-volume HDMI and DisplayPort outputs with the optional driver. FaderNest remembers the last display and offers a picker for ambiguous destinations.
- Recover from playback stalls without switching to direct HDMI. Disconnecting a monitor may move sound to the Mac speakers.
- Check for releases and pre-releases in Settings, automatically once a day or on demand.

### Install

Requires macOS 14+ (Apple silicon or Intel).

1. Download `FaderNest-v0.1.0-universal.zip`, unzip it, and drag **FaderNest.app** to **Applications**.
2. Optional, for HDMI software volume: download `FaderNestAudio-v1.0.pkg` and install it.
3. This build is ad hoc signed and not notarized, so macOS blocks it on first launch. Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. If macOS says the app is damaged, run:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/FaderNest.app"
   ```
4. If macOS blocks the driver package, right-click it in Finder and choose **Open**, or run:
   ```sh
   xattr -d com.apple.quarantine FaderNestAudio-v1.0.pkg
   ```
5. To verify downloads, compare with `SHA256SUMS.txt` (`shasum -a 256 -c SHA256SUMS.txt`).

To update, quit FaderNest and replace the app. Updates are never installed automatically.

### Before installing

Brightness and native volume work without the driver. HDMI software volume requires administrator approval for the driver, Microphone access and a single stereo 48 kHz display stream with no input. Other apps with input access may capture the virtual mix. Choose the physical monitor for initial setup. Selecting FaderNest HDMI while the app is closed produces silence.

DDC/CI support varies by monitor and adapter. On Intel Macs, external-monitor hardware DDC/CI brightness and speaker volume are unavailable in this release, so unsupported displays use software dimming. Identical monitors may also use software dimming. Pause before stopping the bridge or quitting, since direct HDMI playback can be louder.

See the [setup and recovery guide](https://github.com/Davin-X/FaderNest/blob/main/docs/guide.md) for permissions and driver removal.
