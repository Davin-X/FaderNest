import AppKit
import CoreGraphics
import Foundation

/// Brightness for built-in and Apple-made displays. The app drives other monitors over its own DDC code.
public final class SystemDisplayBrightnessBackend: DisplayBrightnessBackend {
    private let displayServices: DisplayServicesBrightness

    public init() {
        self.displayServices = DisplayServicesBrightness()
    }

    public func allDisplays() -> [DisplayInfo] {
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(16, &displayIDs, &displayCount) == .success else { return [] }

        return (0 ..< Int(displayCount)).map { i in
            let id = displayIDs[i]
            let name = Self.displayName(for: id) ?? "Display \(id)"
            return DisplayInfo(displayID: id, isBuiltin: CGDisplayIsBuiltin(id) != 0, name: name)
        }
    }

    public func capability(displayID: CGDirectDisplayID) -> DisplayBrightnessCapability {
        if displayServices.canControl(displayID: displayID) {
            return DisplayBrightnessCapability(isSupported: true, backend: .displayServices)
        }
        return DisplayBrightnessCapability(isSupported: false, backend: .unsupported)
    }

    public func getBrightness(displayID: CGDirectDisplayID) throws -> Float {
        if displayServices.canControl(displayID: displayID) {
            guard let value = displayServices.get(displayID: displayID) else {
                throw MacBrightnessKitError.readFailed(displayID: displayID)
            }
            return value
        }
        throw MacBrightnessKitError.notSupported(displayID: displayID)
    }

    public func setBrightness(displayID: CGDirectDisplayID, value: Float) throws {
        let clamped = max(0.0, min(1.0, value))
        if displayServices.canControl(displayID: displayID) {
            guard displayServices.set(displayID: displayID, value: clamped) else {
                throw MacBrightnessKitError.writeFailed(displayID: displayID)
            }
            return
        }
        throw MacBrightnessKitError.notSupported(displayID: displayID)
    }

    private static func displayName(for displayID: CGDirectDisplayID) -> String? {
        for screen in NSScreen.screens {
            let screenID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            if screenID == displayID {
                return screen.localizedName
            }
        }
        return nil
    }
}
