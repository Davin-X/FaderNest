import CoreGraphics

enum ControlValuePolicy {
    static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }
    static func percentage(_ value: Double) -> Int { Int((value * 100).rounded()) }
}

struct DebounceRevision {
    private(set) var current = 0

    mutating func issue() -> Int {
        current &+= 1
        return current
    }

    func accepts(_ revision: Int) -> Bool { revision == current }
}

struct MuteMemory {
    private(set) var previousVolume = 0.5

    mutating func remember(_ value: Double) {
        if value > 0 { previousVolume = ControlValuePolicy.clamp(value) }
    }

    var restoreVolume: Double { previousVolume > 0 ? previousVolume : 0.5 }
}

struct BrightnessFallbackState {
    private var softwareLevels: [CGDirectDisplayID: Double] = [:]

    func level(for displayID: CGDirectDisplayID) -> Double? { softwareLevels[displayID] }

    mutating func recordSoftwareLevel(_ level: Double, for displayID: CGDirectDisplayID) {
        softwareLevels[displayID] = ControlValuePolicy.clamp(level)
    }

    @discardableResult
    mutating func recoverHardware(for displayID: CGDirectDisplayID) -> Bool {
        softwareLevels.removeValue(forKey: displayID) != nil
    }

    var hasSoftwareLevels: Bool { !softwareLevels.isEmpty }
    var entries: [(CGDirectDisplayID, Double)] { Array(softwareLevels) }

    mutating func clear() { softwareLevels.removeAll() }
}
