<div align="center">

<img src="Resources/FaderNest.png" width="128" alt="FaderNest logo">

# FaderNest

**Screen brightness and HDMI volume from one Mac panel.**

Adjust every connected display from a window or the menu bar, and use <kbd>F10</kbd>–<kbd>F12</kbd> on fixed-volume HDMI monitors by adjusting gain before sound leaves your Mac.

[**Website**](https://davin-x.github.io/FaderNest/) · [Install](#install) · [Features](#features) · [Quick start](#quick-start) · [HDMI audio](#hdmi-audio) · [Permissions](#permissions) · [Using it](#using-it) · [Safety](#safety-and-recovery)

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111111?logo=apple)
![Universal](https://img.shields.io/badge/Apple%20silicon%20%26%20Intel-universal-1f2937)
![Swift 6.3+](https://img.shields.io/badge/Swift-6.3%2B-F05138?logo=swift&logoColor=white)
[![License: MIT](https://img.shields.io/badge/license-MIT-11a08a)](LICENSE)
![Development preview](https://img.shields.io/badge/status-development%20preview-d97706)

<p>
  <img src="docs/assets/app-light.png" width="360" alt="FaderNest in Light Mode showing L27i-4A output switcher and software volume at 25 percent, Built-in Retina Display brightness at 56 percent, and L27i-4A brightness at 100 percent">
  <img src="docs/assets/app-dark.png" width="360" alt="FaderNest in Dark Mode showing L27i-4A output switcher and software volume at 25 percent, Built-in Retina Display brightness at 56 percent, and L27i-4A brightness at 100 percent">
</p>

<sub>Light mode and dark mode. Same colors in the Dock window and menu bar dropdown.</sub>

</div>

---

## Why

macOS dims built-in screens and controls speaker volume effortlessly, but leaves most external HDMI monitors stuck with split controls and no working <kbd>F10</kbd>–<kbd>F12</kbd> volume keys. FaderNest puts brightness, monitor speaker volume, and system audio in one place—and adds an optional virtual driver so fixed-volume stereo HDMI displays respond to your volume slider and keyboard again.

<sub><a href="CHANGELOG.md">Release notes</a>. Release downloads are ad hoc signed and not notarized; local builds are ad hoc signed, and the optional audio driver installer requires administrator approval.</sub>

## Features

| | |
|---|---|
| **Display brightness** | Native `DisplayServices` for built-in and Apple displays, validated DDC/CI (`0x10`) for external monitors, and reversible gamma-table dimming (10% minimum) when hardware control isn't available. |
| **Linked brightness** | Flip **Link brightness** to move every supported display together. Brightness-key mirroring targets external screens. |
| **Audio output** | CoreAudio volume and native mute sync for adjustable devices, with per-device mute memory and stereo balance preservation. |
| **HDMI / DP software volume** | Optional `libASPL` virtual driver and aggregate bridge for single-stream stereo **48 kHz** HDMI or DisplayPort outputs with no input channels. |
| **Monitor contrast** | Hardware slider (10% minimum) whenever an external monitor answers validated DDC/CI contrast requests (`0x12`). |
| **Monitor speakers** | Independent hardware slider whenever an external monitor answers validated DDC/CI speaker requests (`0x62`). |
| **Menu bar & Dock** | Lives as a normal window, a menu bar popover, or menu-bar-only (**Keep in Menu Bar** / **Show in Dock**). |
| **Updates** | Checks GitHub at most once a day while FaderNest runs (can be turned off in Settings) and when you click **Check for Updates**. Nothing downloads or installs on its own. |

## Install

Requires **macOS 14+** on Apple silicon or Intel. The app and optional audio driver are universal binaries.

1. Download `FaderNest-vX.Y.Z-universal.zip` from the [latest release](https://github.com/Davin-X/FaderNest/releases/latest), unzip it, and drag **FaderNest.app** to **Applications**.
2. Download `FaderNestAudio-v1.0.pkg` from the same release for HDMI software volume. The driver is optional.
3. Open FaderNest. On first launch macOS blocks the app because release builds are ad hoc signed and not notarized: open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. If macOS says it is damaged, run:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/FaderNest.app"
   ```
4. If macOS blocks the optional driver package, right-click it in Finder and choose **Open** (or run `xattr -d com.apple.quarantine FaderNestAudio-v1.0.pkg`), then install it.

To update, quit FaderNest and replace the old copy. **Settings → Check for Updates** opens the releases page when a newer version exists.

## Quick start

To build from source, needs **macOS 14+** and Swift 6.3+. The app and optional audio driver are universal binaries for Apple silicon and Intel Macs. On Intel, external-monitor DDC/CI brightness, contrast and speaker controls are not available yet. Unsupported displays use software dimming.

```sh
git clone https://github.com/Davin-X/FaderNest.git
cd FaderNest
./scripts/test.sh
./scripts/package-app.sh
open FaderNest.app
```

Open the app with `open` or Finder so macOS grants permissions to **FaderNest**, not your terminal. The scripts prefer the standalone macOS 26.5 SDK when installed with Command Line Tools. If your default SDK is missing `SwiftUIMacros`, pass a matching SDK explicitly:

```sh
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/test.sh
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/package-app.sh
```

Brightness, monitor speaker DDC/CI, and ordinary CoreAudio volume work without installing the optional audio driver. On Intel Macs, external monitor DDC/CI controls currently fall back to software dimming until an Intel framebuffer DDC backend is available.

## HDMI audio

For fixed-volume stereo **48 kHz** HDMI or DisplayPort displays:

1. In **Audio MIDI Setup**, make sure the physical monitor output is **stereo, 48,000 Hz** (one output stream, no input streams).
2. Install `.build/FaderNestAudio.pkg` (administrator approval required), then restart your Mac or run `sudo killall coreaudiod`.
3. In **System Settings → Sound → Output**, pick the **physical monitor** (or select *FaderNest HDMI* once FaderNest is running and Microphone access is granted—FaderNest will attach the bridge automatically).
4. Open FaderNest, click **Enable HDMI volume**, and allow **Microphone** access for the virtual input.
5. Wait for **Software volume** to appear beside the display name. Try <kbd>F11</kbd> before <kbd>F12</kbd>.

See [setup, recovery, and removal](docs/guide.md) before switching outputs or uninstalling the driver.

## Permissions

| Permission | What it is for | Required |
|---|---|---|
| **Microphone** | Reads the virtual *FaderNest HDMI* stereo input so system sound can be forwarded to your monitor | Only for HDMI software volume |
| **Accessibility** | Mirrors <kbd>F1</kbd> / <kbd>F2</kbd> brightness keys to supported external displays | No (you can still use sliders and <kbd>⌥</kbd><kbd>⌘</kbd><kbd>↑</kbd>/<kbd>↓</kbd>) |

FaderNest never records audio to disk. Because ad hoc signing changes on each rebuild, you may need to remove and re-add an old Accessibility entry after rebuilding.

## Using it

| Key | Does |
|---|---|
| <kbd>F1</kbd> / <kbd>F2</kbd> | Mirror brightness to supported external displays (needs Accessibility) |
| <kbd>F10</kbd> / <kbd>F11</kbd> / <kbd>F12</kbd> | Mute and volume (controls HDMI software volume when active) |
| <kbd>⌥</kbd><kbd>⌘</kbd><kbd>↑</kbd> / <kbd>⌥</kbd><kbd>⌘</kbd><kbd>↓</kbd> | Adjust external brightness while FaderNest is focused |
| <kbd>⌥</kbd><kbd>⌘</kbd><kbd>0</kbd> | Reset software dimming and restore saved display color tables |
| <kbd>⌘</kbd><kbd>R</kbd> | Refresh displays and audio devices |
| <kbd>⌘</kbd><kbd>W</kbd> / <kbd>⌘</kbd><kbd>Q</kbd> | Open **Keep in Menu Bar / Quit Completely / Cancel** |

<sub>Use <kbd>Fn</kbd> if your top row sends standard function keys.</sub>

- **Settings (<kbd>⚙️</kbd>):** Brightness step (`1%`–`10%`), link brightness, key mirroring, remembering each monitor's brightness and volume across reconnects, and automatic or manual update checks.
- **Details (<kbd>ⓘ</kbd>):** Shows why hardware brightness or monitor speaker volume is unavailable on a display.
- **Quit behavior:** Closing the window (`×` or <kbd>⌘</kbd><kbd>W</kbd>), <kbd>⌘</kbd><kbd>Q</kbd>, **Quit…**, or Dock **Quit** asks whether to **Keep in Menu Bar**, **Quit Completely**, or **Cancel**. macOS logout, restart, and shutdown skip the prompt and restore your output automatically.

## Safety and recovery

- **Pause before quitting or stopping.** Returning to a fixed-volume HDMI output removes software attenuation, so direct playback can be louder.
- **10% dimming floor.** Software dimming never blacks out a screen, and saved color tables are restored on quit or <kbd>⌥</kbd><kbd>⌘</kbd><kbd>0</kbd>.
- **Identical monitors protected.** Two displays with the same vendor and model IDs have DDC/CI disabled so FaderNest never edits the wrong monitor.
- **Watchdog recovery.** A stall allows one retry while keeping software volume in the audio path. Unplugging HDMI preserves a new system output or falls back to built-in audio when available. Check the speaker volume before disconnecting.
- **Easy removal.** Quit completely, switch outputs, trash only `/Library/Audio/Plug-Ins/HAL/FaderNestAudio.driver`, restart CoreAudio, and delete `FaderNest.app`.

## Project

```text
Sources/FaderNest/     SwiftUI UI, ControlModel, CoreAudio, DDC/CI, media keys
Sources/AudioBridge/   Private aggregate device & real-time IOProc
Driver/                CoreAudio HAL virtual device (libASPL) + FrameRing.hpp
Tests/                 Swift unit tests + standalone C++ FrameRing test
Resources/             Info.plist, hardened-runtime entitlements, app icon
scripts/               Tests, local builds and release packaging
docs/                  Setup guide and architecture/release checklist
```

[Setup, permissions and recovery](docs/guide.md) · [Architecture and release checks](docs/development.md) · [Dependencies](THIRD_PARTY_NOTICES.md) · [MIT license](LICENSE)
