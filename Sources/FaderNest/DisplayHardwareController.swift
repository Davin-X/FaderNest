import Dispatch
import CoreGraphics
import MacBrightnessKit

struct BrightnessUpdate: Sendable {
    let value: Double
    let mode: DisplayControl.BrightnessMode
    let message: String?
}

actor DisplayHardwareController {
    private let queue = DispatchSerialQueue(label: "com.fadernest.display-io")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    private let brightness = SystemDisplayBrightnessBackend()
    private let ddc = DDCMonitorController()
    private var originals: [CGDirectDisplayID: GammaTable] = [:]
    private var native = Set<CGDirectDisplayID>()
    private var fallback = BrightnessFallbackState()

    func discoverDisplays(_ displayInfos: [DisplayInfo]) -> [DisplayControl] {
        ddc.invalidate()
        native.removeAll()
        let online = Set(displayInfos.map(\.displayID))
        for (id, table) in originals where online.contains(id) && table.identity != GammaTable.fingerprint(id) {
            originals[id] = nil
            fallback.recoverHardware(for: id)
        }
        for id in Array(originals.keys) where !online.contains(id) {
            if CGDisplayIsOnline(id) != 0 { _ = restore(id) }
            // Keep the clean table: macOS can bring the dimmed one back on replug, and capturing that dims twice.
            else { fallback.recoverHardware(for: id) }
        }
        let grouped = Dictionary(grouping: displayInfos) {
            UInt64(CGDisplayVendorNumber($0.displayID)) << 32 | UInt64(CGDisplayModelNumber($0.displayID))
        }
        let ambiguous = Set(grouped.values.filter { $0.count > 1 }.flatMap { $0.map(\.displayID) })
        return displayInfos.compactMap { info in
            guard !Task.isCancelled else { return nil }
            let id = info.displayID
            let useNative = info.isBuiltin || (CGDisplayVendorNumber(id) == 0x610 &&
                brightness.capability(displayID: id).backend == .displayServices)
            if useNative { native.insert(id) }
            let current = useNative ? (try? brightness.getBrightness(displayID: id)).map(Double.init)
                : ambiguous.contains(id) ? nil : ddc.readLevel(.brightness, displayID: id)
            let volume = info.isBuiltin || ambiguous.contains(id) ? nil : ddc.readLevel(.speaker, displayID: id)
            let contrast = info.isBuiltin || ambiguous.contains(id) ? nil : ddc.readLevel(.contrast, displayID: id)
            let recovered = current != nil && restore(id)
            let mode: DisplayControl.BrightnessMode = recovered ? .hardware : .software
            let level = (recovered ? current : fallback.level(for: id)) ?? 1
            return DisplayControl(
                id: info.displayID,
                name: info.name,
                isBuiltIn: info.isBuiltin,
                brightness: level,
                brightnessMode: mode,
                contrast: contrast,
                speakerVolume: volume,
                brightnessMessage: recovered ? nil : "Software dimming scales the color table (10% min, backlight unchanged; ⌥⌘0 restores it). If this monitor supports DDC/CI, check its OSD menu and cable/adapter.",
                speakerVolumeMessage: !info.isBuiltin && volume == nil
                    ? "Hardware speaker control unavailable over DDC/CI (cable/adapter may block it, or monitor lacks VCP 0x62). Software audio volume is separate."
                    : nil
            )
        }
    }

    func setBrightness(_ value: Double, displayID: CGDirectDisplayID, resetOnly: Bool) -> BrightnessUpdate {
        guard !Task.isCancelled, CGDisplayIsOnline(displayID) != 0 else {
            return BrightnessUpdate(value: value, mode: .unavailable, message: "Display disconnected.")
        }
        if resetOnly { return finishDimming(displayID, resetOnly: true) }
        let success: Bool
        if native.contains(displayID) {
            success = (try? brightness.setBrightness(displayID: displayID, value: Float(value))) != nil
        } else {
            success = ddc.writeLevel(.brightness, displayID: displayID, normalizedValue: Float(value))
        }
        if success && restore(displayID) {
            return BrightnessUpdate(value: value, mode: .hardware, message: nil)
        }
        let value = max(0.1, ControlValuePolicy.clamp(value))
        if value == 1 { return finishDimming(displayID, resetOnly: false) }
        if let table = originals[displayID] ?? GammaTable(displayID), table.apply(value, to: displayID) {
            originals[displayID] = table
            fallback.recordSoftwareLevel(value, for: displayID)
            return BrightnessUpdate(
                value: value,
                mode: .software,
                message: "Software dimming only. Use the monitor controls to make it brighter."
            )
        }
        return BrightnessUpdate(value: fallback.level(for: displayID) ?? 1, mode: .unavailable, message: "This display rejected hardware and software brightness control.")
    }

    private func finishDimming(_ id: CGDirectDisplayID, resetOnly: Bool) -> BrightnessUpdate {
        guard originals[id] != nil else {
            return BrightnessUpdate(value: 1, mode: .software, message: resetOnly
                ? "Software dimming is already off."
                : "Software dimming at 100% leaves the backlight unchanged.")
        }
        let restored = restore(id)
        return BrightnessUpdate(value: fallback.level(for: id) ?? 1, mode: .software,
            message: restored ? "Original colors restored." : "Could not restore original colors.")
    }

    func setLevel(_ value: Double, feature: DDCMonitorController.Feature, displayID: CGDirectDisplayID) -> Bool {
        ddc.writeLevel(feature, displayID: displayID, normalizedValue: Float(value))
    }

    func reapplyDimming() {
        for (id, level) in fallback.entries { _ = originals[id]?.apply(level, to: id) }
    }

    func restoreSoftwareDimming() {
        for id in Array(originals.keys) { _ = restore(id) }
    }

    private func restore(_ id: CGDirectDisplayID) -> Bool {
        guard let table = originals[id] else { return true }
        guard table.apply(1, to: id) else { return false }
        originals[id] = nil
        fallback.recoverHardware(for: id)
        return true
    }
}

private struct GammaTable {
    let red, green, blue: [Float]
    let identity: [UInt32]

    static func fingerprint(_ id: CGDirectDisplayID) -> [UInt32] {
        [CGDisplayVendorNumber(id), CGDisplayModelNumber(id), CGDisplaySerialNumber(id), CGDisplayUnitNumber(id)]
    }

    init?(_ id: CGDirectDisplayID) {
        let n = CGDisplayGammaTableCapacity(id)
        guard n > 0 else { return nil }
        var r = [Float](repeating: 0, count: Int(n)), g = r, b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, n, &r, &g, &b, &count) == .success, count > 0 else { return nil }
        red = Array(r.prefix(Int(count)))
        green = Array(g.prefix(Int(count)))
        blue = Array(b.prefix(Int(count)))
        identity = Self.fingerprint(id)
    }

    func apply(_ level: Double, to id: CGDirectDisplayID) -> Bool {
        guard identity == Self.fingerprint(id) else { return false }
        let scale = Float(level)
        return CGSetDisplayTransferByTable(id, UInt32(red.count), red.map { $0 * scale },
                                           green.map { $0 * scale }, blue.map { $0 * scale }) == .success
    }
}
