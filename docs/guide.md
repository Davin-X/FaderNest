# Setup and recovery

## HDMI audio

1. The bridge checks for HDMI or DisplayPort transport. A dock that reports USB may not qualify. In Audio MIDI Setup, select the physical HDMI output. Use stereo, 48,000 Hz. The bridge expects one stereo output and no input on that device.
2. Install the driver package built by the packaging script. Quit audio apps and finish calls first. Restart the Mac or run `sudo killall coreaudiod` in Terminal to restart audio only. This interrupts other audio clients.
3. In System Settings → Sound → Output select the **physical monitor**. Selecting FaderNest HDMI manually can leave audio silent because it has no playback bridge yet.
4. Open FaderNest, choose **Enable HDMI volume** and allow microphone access. The app reads the virtual stereo input. The virtual input also makes system playback available to other apps with input access.
5. Look for **Software volume** beside the display name. Try F11 before F12. Set the monitor’s hardware volume to a comfortable maximum.

Pause playback before stopping the bridge or quitting. Direct playback can be much louder. If playback stalls or the app exits unexpectedly, select the physical output in Sound Settings before resuming.

The virtual device controls playback gain, not the monitor’s own volume number. Some apps choose a specific output. Set them to the system default. System alerts can use a separate device.

## Brightness

Software dimming has a 10% minimum. With FaderNest active, press ⌥⌘0 to restore the saved color tables. DDC controls are disabled for ambiguous displays with matching vendor and model IDs.

Enable mirroring in Settings and allow FaderNest under Privacy & Security → Accessibility. Reopen the controls after granting permission. After replacing a locally signed build you may need to remove its old Accessibility entry and add the new app. Use the information button for per-display limitations. Check the monitor’s DDC/CI setting and connection if software dimming is the only option.

## Recovery and removal

If sound stops after a crash, wake or unplug, select MacBook speakers or the physical monitor in Sound. Stop other virtual mixers before reconnecting. Pause playback before switching to a fixed output. Restart FaderNest and enable HDMI again.

To remove the driver, quit completely, choose another output and use Finder → Go to Folder → `/Library/Audio/Plug-Ins/HAL/`. Move only `FaderNestAudio.driver` to Trash with administrator approval. Restart CoreAudio. Remove FaderNest.app separately.

## Updates

Settings → Check for Updates sends a manual request to GitHub for the latest public release. The link opens GitHub in your browser. No software is downloaded or installed automatically.
