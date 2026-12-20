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
    /// Empty or duplicate UIDs are rejected so ambiguous devices are never matched silently.
    static func resolve(candidates: [BridgeCandidate], rememberedUID: String?) -> BridgeCandidate? {
        let valid = candidates.filter { !$0.uid.isEmpty }
        var counts: [String: Int] = [:]
        for item in valid { counts[item.uid, default: 0] += 1 }
        let unique = valid.filter { counts[$0.uid] == 1 }
        if let rememberedUID, !rememberedUID.isEmpty,
           let match = unique.first(where: { $0.uid == rememberedUID }) {
            return match
        }
        return valid.count == 1 && unique.count == 1 ? unique.first : nil
    }
}

struct RecoveryPolicy {
    // A live fixed-volume monitor must never receive direct audio during a retry.
    static func stopDestination(target: UInt32, alive: Bool, interrupted: Bool,
                                fallback: () -> UInt32) -> UInt32 {
        guard target != 0 else { return 0 }
        guard alive else { return fallback() }
        return interrupted ? 0 : target
    }

    // A stopped aggregate cannot retain a CoreAudio device ID across hotplug.
    // Resolve the last successful session by UID at explicit quit.
    static func quitDestination(uid: String?, candidates: [String]) -> Int? {
        guard let uid, !uid.isEmpty, let index = candidates.firstIndex(of: uid),
              index == candidates.lastIndex(of: uid) else { return nil }
        return index
    }

    static let healthyTicksToReset = 10
    private(set) var retriedAfterDrop = false
    private(set) var userStopped = false
    private(set) var healthyTicks = 0

    mutating func userStarted() {
        userStopped = false
        retriedAfterDrop = false
        healthyTicks = 0
    }

    mutating func userDidStop() {
        userStopped = true
        healthyTicks = 0
    }

    mutating func leftVirtualDevice() {
        userStopped = false
        retriedAfterDrop = false
        healthyTicks = 0
    }

    @discardableResult
    mutating func observeRoute(isVirtual: Bool, isBridging: Bool, isRecovering: Bool) -> Bool {
        guard !isVirtual, !isBridging, !isRecovering else { return false }
        leftVirtualDevice()
        return true
    }

    mutating func recordHealthyTick() {
        healthyTicks += 1
        if healthyTicks >= Self.healthyTicksToReset {
            retriedAfterDrop = false
        }
    }

    mutating func shouldAutoRecover(interrupted: Bool, deviceReady: Bool, micAuthorized: Bool) -> Bool {
        guard interrupted, !userStopped, !retriedAfterDrop, deviceReady, micAuthorized else {
            return false
        }
        retriedAfterDrop = true
        healthyTicks = 0
        return true
    }
}

struct PublishedRelease: Decodable {
    let tag_name: String
    let prerelease: Bool
    let draft: Bool

    var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }

    static func newest(in releases: [Self]) -> Self? {
        releases.filter { !$0.draft && $0.version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil }
            .max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
    }
}
