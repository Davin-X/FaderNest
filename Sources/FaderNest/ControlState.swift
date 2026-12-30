import CoreGraphics
import Foundation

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

/// Last brightness and monitor volume per display, so a re-docked monitor comes back as you left it.
struct DisplayMemory {
    struct Levels: Codable, Equatable { var brightness: Double?; var volume: Double?; var ddc: Bool? }

    private let defaults: UserDefaults
    private let key = "displayMemory"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var store: [String: Levels] {
        get { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Levels].self, from: $0) } ?? [:] }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    func levels(for id: String) -> Levels? { store[id] }

    func remember(brightness: Double? = nil, volume: Double? = nil, for id: String) {
        var all = store
        var entry = all[id] ?? Levels()
        if let brightness { entry.brightness = ControlValuePolicy.clamp(brightness) }
        if let volume { entry.volume = ControlValuePolicy.clamp(volume) }
        all[id] = entry
        store = all
    }

    func forgetBrightness(for id: String) {
        var all = store
        all[id]?.brightness = nil
        store = all
    }

    func rememberDDC(for id: String) {
        guard store[id]?.ddc != true else { return }
        var all = store
        all[id, default: Levels()].ddc = true
        store = all
    }

    func needsDDC(_ id: String, mode: DisplayControl.BrightnessMode) -> Bool {
        mode != .hardware && store[id]?.ddc == true
    }

    /// Vendor, model and serial. Displays sharing vendor and model are skipped: they cannot be told apart safely.
    static func identity(of id: CGDirectDisplayID, among all: [CGDirectDisplayID]) -> String? {
        let model = { (d: CGDirectDisplayID) in "\(CGDisplayVendorNumber(d))-\(CGDisplayModelNumber(d))" }
        guard all.filter({ model($0) == model(id) }).count == 1 else { return nil }
        return "\(model(id))-\(CGDisplaySerialNumber(id))"
    }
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
    func merging(_ edit: Self, brightness: RefreshEdit, contrast: RefreshEdit, speaker: RefreshEdit) -> Self {
        var merged = self
        if brightness.keepEdit {
            merged.brightness = edit.brightness
            merged.brightnessMode = edit.brightnessMode
            merged.brightnessMessage = edit.brightnessMessage
        }
        if contrast.keepEdit {
            merged.contrast = edit.contrast
            merged.contrastMessage = edit.contrastMessage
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

struct SavedAudioState: Equatable {
    var volume: Double
    var muted: Bool
}

struct HDMIReconnectPolicy {
    static let maxAttempts = 2
    static let healthyTicksToReset = RecoveryPolicy.healthyTicksToReset

    private(set) var rememberedUID: String?
    private(set) var savedAudio: SavedAudioState?
    private(set) var waitingForReconnect = false
    private(set) var manualOverride = false
    private(set) var attempts = 0
    private(set) var healthyTicks = 0
    private var hadSessionBeforeSleep = false

    init(rememberedUID: String? = nil, savedAudio: SavedAudioState? = nil, waitingForReconnect: Bool = false) {
        self.rememberedUID = rememberedUID?.isEmpty == true ? nil : rememberedUID
        self.savedAudio = savedAudio.map { SavedAudioState(volume: ControlValuePolicy.clamp($0.volume), muted: $0.muted) }
        self.waitingForReconnect = self.rememberedUID != nil && waitingForReconnect
    }

    mutating func sessionStarted(uid: String, audio: SavedAudioState) {
        guard !uid.isEmpty else { return }
        rememberedUID = uid
        savedAudio = SavedAudioState(volume: ControlValuePolicy.clamp(audio.volume), muted: audio.muted)
        waitingForReconnect = false
        manualOverride = false
        healthyTicks = 0
    }

    mutating func updateSavedAudio(volume: Double, muted: Bool) {
        savedAudio = SavedAudioState(volume: ControlValuePolicy.clamp(volume), muted: muted)
    }

    mutating func noteDisconnected() {
        guard rememberedUID != nil else { return }
        waitingForReconnect = true
        attempts = 0
        healthyTicks = 0
    }

    mutating func noteManualOverride() {
        manualOverride = true
        waitingForReconnect = false
        hadSessionBeforeSleep = false
        healthyTicks = 0
    }

    mutating func noteSleep(activeSession: Bool) {
        hadSessionBeforeSleep = activeSession && !manualOverride && rememberedUID != nil
    }

    mutating func noteWake() -> Bool {
        guard hadSessionBeforeSleep, !manualOverride, rememberedUID != nil else {
            hadSessionBeforeSleep = false
            return false
        }
        hadSessionBeforeSleep = false
        waitingForReconnect = true
        attempts = 0
        healthyTicks = 0
        return true
    }

    mutating func userStarted() {
        manualOverride = false
        attempts = 0
        healthyTicks = 0
    }

    mutating func recordHealthyTick() {
        healthyTicks += 1
        if healthyTicks >= Self.healthyTicksToReset {
            attempts = 0
        }
    }

    /// Distinguishes a manual route change in Sound Settings from an unplug fallback.
    mutating func observeExternalRoute(
        isVirtual: Bool,
        isBuiltIn: Bool,
        isBluetooth: Bool,
        rememberedAlive: Bool,
        isBridging: Bool,
        isTransitioning: Bool
    ) {
        guard !isBridging, !isTransitioning, !isVirtual else { return }
        if rememberedAlive || (!isBuiltIn && !isBluetooth && !waitingForReconnect) {
            manualOverride = true
            waitingForReconnect = false
        }
    }

    mutating func shouldReconnect(
        enabled: Bool,
        candidateUIDs: [String],
        currentIsBluetooth: Bool,
        micAuthorized: Bool,
        driverInstalled: Bool
    ) -> Bool {
        guard enabled,
              waitingForReconnect,
              !manualOverride,
              !currentIsBluetooth,
              micAuthorized,
              driverInstalled,
              attempts < Self.maxAttempts,
              let target = rememberedUID,
              !target.isEmpty,
              candidateUIDs.filter({ $0 == target }).count == 1 else {
            return false
        }
        attempts += 1
        healthyTicks = 0
        return true
    }
}

struct PublishedRelease: Decodable, Equatable {
    let tag_name: String
    let prerelease: Bool
    let draft: Bool

    var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }

    static func newest(in releases: [Self]) -> Self? {
        releases.filter { !$0.draft && $0.version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil }
            .max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
    }
}
