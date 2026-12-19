# FaderNest

Control screen brightness and HDMI volume from a Mac window or the menu bar. FaderNest can give the Mac volume keys control over a fixed-volume HDMI display by adjusting sound before it reaches the monitor.

**Development preview · macOS 26+ · Apple silicon · MIT**
No published release yet. The local builds are ad hoc signed and the driver installer requires an administrator.

## What works where

| Control | How it works |
| --- | --- |
| Display brightness | Native display controls or DDC/CI where supported. Software dimming can darken an unsupported screen. |
| Linked displays | Move one slider to adjust all supported displays. Keyboard mirroring targets external screens. |
| Audio | CoreAudio for adjustable outputs. Optional virtual driver for fixed stereo HDMI at 48 kHz. |
| Monitor speakers | Independent hardware control when the monitor responds to DDC/CI volume requests. |
| Keyboard | F1/F2 for brightness mirroring, F10–F12 for macOS mute and volume. Use Fn if your top row sends function keys. |

## Build from source

Install a Swift 6.3+ toolchain and a compatible macOS SDK. The packaging script fetches a pinned copy of libASPL and builds the app and optional driver.

```sh
git clone https://github.com/Davin-X/FaderNest.git
cd FaderNest
./scripts/test.sh
./scripts/package-app.sh
open FaderNest.app
```

You can use brightness and ordinary system volume without installing a driver. For HDMI, install `.build/FaderNestAudio.pkg`, restart CoreAudio, choose the physical display in Sound, then click **Enable HDMI volume**. See [setup and recovery](docs/guide.md) before switching outputs.

## Everyday use

- Open the gear for brightness steps, key mirroring and manual update checks.
- Press ⌥⌘↑ or ⌥⌘↓ in FaderNest to adjust external brightness. Press ⌘R to refresh devices.
- Choose **Keep in Menu Bar** to hide the Dock window while keeping audio running. **Show in Dock** brings it back.
- Pause loud playback before **Quit Completely**. Restoring a fixed-volume output removes software attenuation.

## Project

[Setup, permissions and troubleshooting](docs/guide.md) · [Architecture and release checks](docs/development.md) · [MIT license](LICENSE) · [Dependencies](THIRD_PARTY_NOTICES.md)
