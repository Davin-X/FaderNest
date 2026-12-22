import CoreGraphics

public enum MacBrightnessKitError: Error, Sendable, Equatable {
    /// The display has no controllable backend (DisplayServices).
    case notSupported(displayID: CGDirectDisplayID)
    /// A read attempt against the selected backend failed.
    /// The symbol returned a non-zero status.
    case readFailed(displayID: CGDirectDisplayID)
    /// A write attempt against the selected backend failed.
    case writeFailed(displayID: CGDirectDisplayID)
}

extension MacBrightnessKitError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .notSupported(let id):
            return "Display \(id) is not supported for brightness control"
        case .readFailed(let id):
            return "Failed to read brightness for display \(id)"
        case .writeFailed(let id):
            return "Failed to write brightness for display \(id)"
        }
    }
}
