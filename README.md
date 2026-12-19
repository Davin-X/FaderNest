# FaderNest

A native macOS app that brings multi-display brightness and audio controls into one panel, available as both a window and a menu bar popover.

## Features

- Lists connected displays and adjusts brightness when the display and connection support it.
- Mirrors the Mac brightness media keys to supported displays after Accessibility permission is granted.
- Adjusts the default macOS audio output when that device exposes a system volume control.
- Provides a normal control window and a menu bar popover.

## Requirements

- macOS 26 or later
- Apple Silicon Mac for generic external-monitor DDC/CI control
- Swift 6.3 or later

External hardware brightness depends on the monitor, cable, adapter, and dock. If DDC/CI brightness cannot be read or written, FaderNest falls back to software dimming; this can darken a display but cannot raise its actual backlight. DisplayLink connections do not pass the DDC/CI path used by the current brightness backend. Monitor speaker volume appears only when the monitor exposes DDC/CI VCP volume (0x62). For fixed-volume stereo HDMI outputs, the optional FaderNest driver adds software gain and mute at 48 kHz. It does not change the monitor's own volume setting.

## HDMI volume

Run `./scripts/package-app.sh` to build the app and `.build/FaderNestAudio.pkg`. These are local development builds without Apple notarization. Install the package as an administrator and restart CoreAudio or restart the Mac. Select the physical HDMI display in Sound settings, then click **Enable HDMI volume** in FaderNest. Grant microphone permission for the virtual loopback input. The driver exposes system playback as a virtual input to apps with audio input access.

Keep FaderNest running while using the virtual device. If playback stops, select the physical output again in Sound settings. To uninstall, quit FaderNest, remove only `/Library/Audio/Plug-Ins/HAL/FaderNestAudio.driver` and restart CoreAudio. Software attenuation ends when routing stops, so lower the monitor volume first.

## Build and launch

Build a Finder-launchable app bundle:

```sh
./scripts/package-app.sh
```

Then open `FaderNest.app` from Finder. It opens the main control window and remains available from the menu bar. To run the Swift executable directly during development, use `swift run`.

The first launch may require allowing the app in **System Settings → Privacy & Security → Accessibility** before the brightness media keys can be mirrored.

## Project layout

- `Sources/FaderNest/` — SwiftUI menu bar UI, display brightness adapter, CoreAudio volume control, and keyboard media-key listener.
- `Package.swift` — Swift Package Manager configuration and dependency declaration.
- `Resources/Info.plist` — app bundle metadata used by the packaging script.
- `scripts/package-app.sh` — builds and ad-hoc signs the local `.app` bundle.

The generated `.app` bundle and Swift build output are ignored by Git. Rebuild the bundle with the script above.
