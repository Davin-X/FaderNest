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

enum MuteAction: Equatable {
    case native(Bool), silence, restore

    static func decide(volume: Double, nativeMute: Bool?) -> Self {
        guard volume > 0 else { return .restore }
        guard let nativeMute else { return .silence }
        return .native(!nativeMute)
    }
}

extension ControlValuePolicy {
    static func scaledLevels(_ levels: [Float], target: Float) -> [Float] {
        let peak = levels.max() ?? 0
        return levels.map { peak > 0 ? target * ($0 / peak) : target }
    }
}

struct RefreshEdit {
    let pending: Bool
    let start: Int?
    let current: Int?
    var keepEdit: Bool { pending || start != current }
}

extension DisplayControl {
    func merging(_ edit: Self, brightness: RefreshEdit, speaker: RefreshEdit) -> Self {
        var merged = self
        if brightness.keepEdit {
            merged.brightness = edit.brightness
            merged.brightnessMode = edit.brightnessMode
            merged.brightnessMessage = edit.brightnessMessage
        }
        if speaker.keepEdit {
            merged.speakerVolume = edit.speakerVolume
            merged.speakerVolumeMessage = edit.speakerVolumeMessage
            merged.speakerWriteFailed = edit.speakerWriteFailed
        }
        return merged
    }
}

struct BridgeCandidate: Equatable {
    let uid: String
    let name: String
}

enum BridgeDestination {
    /// Choose the remembered compatible output if still connected, or the sole candidate.
    static func resolve(candidates: [BridgeCandidate], rememberedUID: String?) -> BridgeCandidate? {
        if let rememberedUID, let match = candidates.first(where: { $0.uid == rememberedUID }) {
            return match
        }
        return candidates.count == 1 ? candidates.first : nil
    }
}
