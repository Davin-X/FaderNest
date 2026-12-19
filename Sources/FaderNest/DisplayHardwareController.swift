import CoreGraphics
import MacBrightnessKit

struct BrightnessUpdate: Sendable {
    let value: Double
    let mode: DisplayControl.BrightnessMode
    let message: String?
}

actor DisplayHardwareController {
    private let brightness = SystemDisplayBrightnessBackend()
    private let speakerVolume = DDCMonitorVolumeController()
    private var fallback = BrightnessFallbackState()

    func discoverDisplays(_ displayInfos: [DisplayInfo]) -> [DisplayControl] {
        displayInfos.map { info in
            let current = try? brightness.getBrightness(displayID: info.displayID)
            let volume = speakerVolume.readVolume(displayID: info.displayID)
            let mode: DisplayControl.BrightnessMode = current == nil ? .software : .hardware
            let level: Double
            if mode == .software {
                level = fallback.level(for: info.displayID) ?? 1
            } else {
                if fallback.recoverHardware(for: info.displayID) {
                    restoreColorSyncSettingsPreservingSoftwareFallbacks()
                }
                level = Double(current ?? 1)
            }
            return DisplayControl(
                id: info.displayID,
                name: info.name,
                isBuiltIn: info.isBuiltin,
                brightness: level,
                brightnessMode: mode,
                speakerVolume: volume.map { Double($0.current) / Double(max(1, $0.maximum)) },
                brightnessMessage: current == nil ? "Hardware brightness unavailable here; software dimming can only lower it." : nil,
                speakerVolumeMessage: !info.isBuiltin && volume == nil
                    ? "Monitor volume unavailable over DDC/CI. Check DDC/CI and the display connection."
                    : nil
            )
        }
    }

    func setBrightness(_ value: Double, displayID: CGDirectDisplayID) -> BrightnessUpdate {
        do {
            try brightness.setBrightness(displayID: displayID, value: Float(value))
            if fallback.recoverHardware(for: displayID) {
                restoreColorSyncSettingsPreservingSoftwareFallbacks()
            }
            return BrightnessUpdate(value: value, mode: .hardware, message: nil)
        } catch {
            // Fall through to a reversible software dim only when a hardware write fails.
        }

        if applySoftwareDimming(value, displayID: displayID) {
            fallback.recordSoftwareLevel(value, for: displayID)
            return BrightnessUpdate(
                value: value,
                mode: .software,
                message: "Software dimming only. Use the monitor controls to make it brighter."
            )
        }
        return BrightnessUpdate(value: fallback.level(for: displayID) ?? 1, mode: .unavailable, message: "This display rejected hardware and software brightness control.")
    }

    func setSpeakerVolume(_ value: Double, displayID: CGDirectDisplayID) -> Bool {
        speakerVolume.writeVolume(displayID: displayID, normalizedValue: Float(value))
    }

    func restoreSoftwareDimming() {
        guard fallback.hasSoftwareLevels else { return }
        CGDisplayRestoreColorSyncSettings()
        fallback.clear()
    }

    private func applySoftwareDimming(_ value: Double, displayID: CGDirectDisplayID) -> Bool {
        let level = Float(ControlValuePolicy.clamp(value))
        return CGSetDisplayTransferByFormula(
            displayID,
            0, level, 1,
            0, level, 1,
            0, level, 1
        ) == .success
    }

    private func restoreColorSyncSettingsPreservingSoftwareFallbacks() {
        CGDisplayRestoreColorSyncSettings()
        for (displayID, level) in fallbackLevels {
            _ = applySoftwareDimming(level, displayID: displayID)
        }
    }

    private var fallbackLevels: [(CGDirectDisplayID, Double)] {
        // The state intentionally exposes only the currently dimmed displays.
        fallback.entries
    }
}
