# Setup, Permissions, and Recovery

FaderNest supports macOS 14 and later on Apple silicon and Intel. On Intel Macs, external monitor DDC/CI brightness, contrast and monitor speaker controls are not available yet. Unsupported external displays use software dimming. The HDMI audio driver is built for both architectures.

## Install

1. Download `FaderNest-vX.Y.Z-universal.zip` from [GitHub Releases](https://github.com/Davin-X/FaderNest/releases/latest), unzip it and drag **FaderNest.app** to **Applications**.
2. Open the app. Release builds are ad hoc signed and not notarized by Apple, so allow it in **System Settings → Privacy & Security → Open Anyway**. If macOS says the app is damaged, run `xattr -dr com.apple.quarantine "/Applications/FaderNest.app"`.
3. Install `FaderNestAudio-v1.0.pkg` from the same release only if you need HDMI software volume; if macOS blocks it, right-click it in Finder and choose **Open**.

## HDMI / DisplayPort Software Volume

1. The bridge requires **HDMI** or **DisplayPort** transport. Docks or hubs that expose audio as USB do not qualify.
2. In **Audio MIDI Setup**, confirm the physical display output is set to **stereo, 48,000 Hz** (one output stream, zero input streams).
3. Install `FaderNestAudio-v1.0.pkg` from the release (or `.build/FaderNestAudio.pkg` from `./scripts/package-app.sh`). Finish calls and quit audio apps first, then restart your Mac or run `sudo killall coreaudiod` in Terminal to reload CoreAudio.
4. In **System Settings → Sound → Output**, select the **physical monitor**. If you select *FaderNest HDMI* while FaderNest is running and Microphone access is already granted, FaderNest auto-bridges to your remembered or sole compatible display (or shows a **Choose display…** menu if multiple displays are connected). If FaderNest is quit, *FaderNest HDMI* produces silence.
5. Open FaderNest, click **Enable HDMI volume**, and allow **Microphone** access. The app reads the virtual stereo input to forward system sound to your monitor. Note that other apps granted Microphone access can also capture that virtual input.
6. Confirm **Software volume** appears next to the display name. Try `F11` before `F12`, and set the monitor’s own hardware volume to a comfortable ceiling.

Pause playback before stopping the bridge, switching outputs, or quitting completely—direct playback on a fixed-volume display can be significantly louder.

The virtual device adjusts playback gain in software, not the monitor’s internal volume register. Apps pinned to a specific output device bypass the system default; switch them to **System Default**. System alert sounds may route to a separate device.

## Display Brightness and Key Mirroring

- **Hardware brightness:** Built-in and Apple (`0x610`) displays use `DisplayServices`. External monitors use validated DDC/CI (`0x10`) when supported by the monitor, cable, and adapter.
- **Software dimming:** Unsupported displays fall back to reversible per-display gamma-table dimming with a **10% minimum**. Press `⌥⌘0` while FaderNest is focused to restore saved color tables.
- **Contrast:** The slider appears only when the monitor reports contrast support over DDC/CI. It stops at 10% so the picture stays readable.
- **Identical monitors:** If two connected displays share the same vendor and model IDs, DDC/CI controls are disabled to avoid adjusting the wrong monitor.
- **Brightness key mirroring:** Enable mirroring in **Settings** and grant access in **System Settings → Privacy & Security → Accessibility**. Reopen FaderNest’s menu afterward. After replacing a locally ad hoc signed build, you may need to remove the old Accessibility entry and re-add the new app.
- Click the **`ⓘ`** button on a display card to inspect why hardware brightness or monitor speaker control is unavailable.

## Quit and Menu Bar Behavior

Closing the window (`×` or `⌘W`), pressing `⌘Q`, clicking **Quit…**, or quitting from the **Dock icon** prompts with:

- **Keep in Menu Bar:** Hides the main window and Dock icon while keeping controls and HDMI audio active. Click **Show in Dock** in the menu bar popover to bring the window back.
- **Quit Completely:** Restores the original audio output, shuts down the aggregate bridge, and restores saved gamma tables before exiting.
- **Cancel:** Keeps FaderNest running as-is.

During macOS **logout, restart, or shutdown** (`willPowerOffNotification`), FaderNest skips the prompt and shuts down automatically.

## Recovery and Removal

**Unplugging HDMI during software playback** preserves any new output selected by macOS. If the default is still virtual or unavailable, FaderNest tries a built-in output. Sound may become audible through the Mac speakers at their own volume. Pause before disconnecting if you need privacy. Reconnecting the cable does not take over an active speaker or headphone route. Select the display or FaderNest HDMI again.

**If playback stalls with HDMI still connected**, FaderNest keeps the virtual route selected and tries to restart once. Ten healthy checks (about 20 seconds) allow another retry. If recovery fails, playback may stay silent. Check the destination and click **Enable HDMI volume** to retry.

If audio stops after a crash, sleep/wake, or cable unplug:

1. Pause playback and select **MacBook Speakers** or your physical display in **System Settings → Sound → Output**.
2. Stop any other virtual audio mixers before reconnecting.
3. Lower the monitor volume before resuming direct playback.
4. Reopen FaderNest and enable HDMI volume again.

**If FaderNest crashes or is force-quit while software dimming is active**, the dimmed color table may persist. Reopen FaderNest and press `⌥⌘0`, or restart or log out, to restore the original colors. The dimming floor is 10%, so the screen stays readable.

To uninstall the optional virtual driver:

1. Quit FaderNest completely and switch your system output to another device.
2. In Finder, choose **Go → Go to Folder…** and open `/Library/Audio/Plug-Ins/HAL/`.
3. Move only `FaderNestAudio.driver` to Trash (requires administrator approval).
4. Restart your Mac or run `sudo killall coreaudiod`.
5. Delete `FaderNest.app` separately.

## Updates

FaderNest checks GitHub at most once a day while it runs (turn this off in Settings) and when you click **Settings → Check for Updates**. The request asks for up to 10 recent releases, including pre-releases. FaderNest compares numeric `X.Y.Z` or `vX.Y.Z` tags and labels newer pre-releases. Nothing is downloaded or installed automatically.
