import AudioBridge
import AVFoundation
import AppKit
import ApplicationServices
import CoreGraphics
import MacBrightnessKit
import SwiftUI

struct DisplayControl: Identifiable, Sendable {
    enum BrightnessMode: String, Sendable {
        case hardware = "HARDWARE"
        case software = "DIM ONLY"
        case unavailable = "UNAVAILABLE"
    }

    let id: CGDirectDisplayID
    let name: String
    let isBuiltIn: Bool
    var brightness: Double
    var brightnessMode: BrightnessMode
    var contrast: Double?
    var speakerVolume: Double?
    var brightnessMessage: String?
    var contrastMessage: String?
    var speakerVolumeMessage: String?
    var speakerWriteFailed = false

    var brightnessSupported: Bool { brightnessMode != .unavailable }
}

@MainActor
final class ControlModel: ObservableObject {
    @Published private(set) var displays: [DisplayControl] = []
    @Published var outputVolume = 0.5
    @Published private(set) var outputName = "Default output"
    @Published private(set) var canControlOutput = false
    @Published private(set) var isKeyMirroringEnabled = false
    @Published private(set) var audioMessage: String?
    @Published private(set) var keyMessage = "Brightness keys can mirror to external displays."
    @Published var linksBrightness = UserDefaults.standard.bool(forKey: "link") {
        didSet { UserDefaults.standard.set(linksBrightness, forKey: "link") }
    }
    @Published var mirrorKeys = UserDefaults.standard.object(forKey: "mirror") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(mirrorKeys, forKey: "mirror")
            checkKeyAccess()
        }
    }
    @Published var step = UserDefaults.standard.object(forKey: "step") as? Double ?? 0.05 {
        didSet { UserDefaults.standard.set(step, forKey: "step") }
    }
    @Published var restoreDisplayLevels = UserDefaults.standard.object(forKey: "restoreDisplayLevels") as? Bool ?? true {
        didSet { UserDefaults.standard.set(restoreDisplayLevels, forKey: "restoreDisplayLevels") }
    }
    private let memory = DisplayMemory()
    @Published var autoReconnectHDMI = UserDefaults.standard.object(forKey: "autoReconnectHDMI") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoReconnectHDMI, forKey: "autoReconnectHDMI")
            if autoReconnectHDMI {
                scheduleAudioRefresh()
            } else {
                cancelReconnectTask()
            }
        }
    }

    func resetDimming() {
        for display in displays where display.brightnessMode == .software {
            updateBrightness(1, for: display.id, resetOnly: true)
        }
    }

    func adjustExternal(_ direction: Double) {
        for display in displays where !display.isBuiltIn && display.brightnessSupported {
            updateBrightness(ControlValuePolicy.clamp(display.brightness + step * direction), for: display.id)
        }
    }

    private let hardware = DisplayHardwareController()
    private let displayDiscovery = SystemDisplayBrightnessBackend()
    private let mediaKeys = MediaKeyMonitor()
    private struct DDCControl: Hashable { let id: CGDirectDisplayID; let feature: DDCMonitorController.Feature }
    private var acceptedLevels: [DDCControl: Double] = [:]
    private var refreshTask: Task<Void, Never>?
    private var pendingBrightness: [CGDirectDisplayID: Task<Void, Never>] = [:]
    private var pendingBrightnessValue: [CGDirectDisplayID: (value: Double, resetOnly: Bool, revision: Int)] = [:]
    private var brightnessWorkerGeneration: [CGDirectDisplayID: UInt64] = [:]
    private var nextBrightnessGeneration: UInt64 = 0
    private var pendingLevels: [DDCControl: Task<Void, Never>] = [:]
    private var brightnessRevisions: [CGDirectDisplayID: DebounceRevision] = [:]
    private var levelRevisions: [DDCControl: DebounceRevision] = [:]
    private var outputUID = ""
    private var remembered: [String: MuteMemory] = [:]
    @Published private(set) var nativeMute: Bool?
    var muted: Bool { nativeMute == true || outputVolume == 0 }
    private let bridge = PlaybackBridge.shared
    private var watchdog: Task<Void, Never>?
    @Published private(set) var compatible = false
    @Published private(set) var stopping = false
    @Published private(set) var driverInstalled = false
    @Published private(set) var micStatus: AVAuthorizationStatus = .notDetermined
    @Published private(set) var routeStatus = ""
    @Published private(set) var availableDestinations: [AudioOutputControl.CompatibleOutput] = []
    @Published private(set) var outputDevices: [AudioOutputControl.CompatibleOutput] = []
    @Published private(set) var activeOutputID: AudioDeviceID = 0
    private var resolvedVirtualDestination: AudioOutputControl.CompatibleOutput?
    private var reconnect: HDMIReconnectPolicy
    private var reconnectTask: Task<Void, Never>?
    private var lastPhysicalDevice: AudioDeviceID = 0
    private var recovery = RecoveryPolicy()
    private var sessionUID: String?
    private var recoveringBridge = false
    private var autoBridgeAttempted = false

    private func persistReconnectState() {
        let defaults = UserDefaults.standard
        if let uid = reconnect.rememberedUID, !uid.isEmpty {
            defaults.set(uid, forKey: "lastHDMIOutputUID")
        }
        if let saved = reconnect.savedAudio {
            defaults.set(saved.volume, forKey: "lastHDMIVolume")
            defaults.set(saved.muted, forKey: "lastHDMIMuted")
        }
    }

    private func cancelReconnectTask() {
        reconnectTask?.cancel()
        reconnectTask = nil
    }

    @Published private(set) var bridging = false
    @Published private(set) var starting = false
    private var observation: OutputObservation?
    private var audioRefresh: Task<Void, Never>?
    @Published private(set) var destination = ""

    private func scheduleAudioRefresh() {
        guard !shuttingDown, audioRefresh == nil else { return }
        audioRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(30))
            guard let self else { return }
            self.audioRefresh = nil
            if !self.starting { self.refreshAudio() }
        }
    }

    private func confirmStopBridge() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Stop software volume?"
        alert.informativeText = "Direct playback can be louder. Pause audio or lower the monitor volume first."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Stop")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    func toggleBridge() {
        guard !shuttingDown, !starting, !stopping else { return }
        if bridging {
            guard confirmStopBridge() else { return }
            stopBridge(userInitiated: true)
            UserDefaults.standard.set(true, forKey: "hdmiStopped")
            return
        }
        cancelReconnectTask()
        recovery.userStarted()
        reconnect.userStarted()
        autoBridgeAttempted = false
        if FNDefault() == FNVirtual(), let resolved = resolvedVirtualDestination {
            startBridge(for: resolved.id, name: resolved.name, uid: resolved.uid)
            return
        }
        let target = FNDefault()
        guard FNCompatible(target) else {
            refreshAudio()
            audioMessage = "Select a stereo HDMI or DisplayPort output at 48 kHz."
            return
        }
        startBridge(for: target, name: outputName, uid: outputUID)
    }

    func selectBridgeDestination(_ output: AudioOutputControl.CompatibleOutput) {
        guard !shuttingDown, !starting, !stopping else { return }
        cancelReconnectTask()
        recovery.userStarted()
        reconnect.userStarted()
        autoBridgeAttempted = false
        startBridge(for: output.id, name: output.name, uid: output.uid)
    }

    func selectOutputDevice(_ output: AudioOutputControl.CompatibleOutput) {
        guard !shuttingDown, !starting, !stopping, output.id != activeOutputID else { return }
        if bridging && output.id == lastPhysicalDevice {
            guard confirmStopBridge() else { return }
        }
        guard AudioOutputControl.setDefaultOutput(output.id) else {
            audioMessage = "Could not switch audio output to \(output.name)."
            return
        }
        cancelReconnectTask()
        reconnect.noteManualOverride()
        if bridging {
            // Picking the bridged display itself means "I want direct HDMI"; keep it after quitting.
            if output.id == lastPhysicalDevice { UserDefaults.standard.set(true, forKey: "hdmiStopped") }
            stopBridge(userInitiated: true)
        } else {
            refreshAudio()
        }
    }

    private func startBridge(for target: AudioDeviceID, name: String, uid: String,
                             isRecovery: Bool = false, isAutoReconnect: Bool = false) {
        guard FNCompatible(target) else {
            refreshAudio()
            audioMessage = "Select a stereo HDMI or DisplayPort output at 48 kHz."
            return
        }
        let loopID = FNVirtual()
        guard loopID != 0 else {
            audioMessage = "Install FaderNestAudio.pkg and restart your Mac first."
            return
        }
        let expectedDefault = FNDefault()
        let restoredAudio = (isAutoReconnect || (expectedDefault == loopID && uid == reconnect.rememberedUID))
            ? reconnect.savedAudio : nil
        if let restoredAudio {
            AudioOutputControl.applyVirtualState(volume: Float(restoredAudio.volume),
                                                 muted: restoredAudio.muted,
                                                 virtualID: loopID)
        }
        starting = true
        recoveringBridge = isRecovery
        Task { [self] in
            defer {
                starting = false
                recoveringBridge = false
            }
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                refreshAudio()
                audioMessage = "Allow Microphone access for the virtual input in Privacy & Security."
                return
            }
            guard !shuttingDown else { return }
            let nowDefault = FNDefault()
            let currentLoop = FNVirtual()
            guard target != 0, nowDefault == expectedDefault,
                  (isAutoReconnect || (!isRecovery && nowDefault == target) || (currentLoop != 0 && nowDefault == currentLoop)) else {
                refreshAudio()
                audioMessage = "The output changed. Select your display and enable HDMI volume again."
                return
            }
            if let restoredAudio, currentLoop != 0 {
                AudioOutputControl.applyVirtualState(volume: Float(restoredAudio.volume),
                                                     muted: restoredAudio.muted,
                                                     virtualID: currentLoop)
            }
            destination = name
            let work = Task { await bridge.start(target, expectedDefault: nowDefault) }
            startup = work
            let status = await work.value
            startup = nil
            guard !shuttingDown else { return }
            guard status == 0 else {
                refreshAudio()
                audioMessage = switch status {
                case -1: "The output changed. Select your display and try again."
                case -2: "Select the physical display in Sound and check the FaderNest driver."
                case -3: "Choose a single stereo output at 48 kHz without input channels."
                case -4: "Cannot identify the display. Reconnect it and refresh."
                case -5: "Playback did not start. Check your display connection and try again."
                default: "HDMI playback failed. Check Sound Settings and try again."
                }
                return
            }
            cancelReconnectTask()
            let activeAudio = restoredAudio ?? SavedAudioState(
                volume: AudioOutputControl.currentOutput().flatMap { $0.volume.map(Double.init) } ?? outputVolume,
                muted: AudioOutputControl.currentOutput()?.muted ?? (nativeMute == true)
            )
            if !uid.isEmpty {
                UserDefaults.standard.set(false, forKey: "hdmiStopped")
                reconnect.sessionStarted(uid: uid, audio: activeAudio)
                persistReconnectState()
            }
            if let restoredAudio {
                outputVolume = restoredAudio.volume
                nativeMute = restoredAudio.muted
            }
            sessionUID = uid
            lastPhysicalDevice = target
            if !isRecovery { recovery.userStarted() }
            recoveringBridge = false
            bridging = true
            watchdog = Task { [weak self, bridge] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled, let self, self.bridging else { return }
                    let healthy = await bridge.healthy()
                    guard !Task.isCancelled else { return }
                    if !healthy {
                        self.stopBridge(interrupted: true)
                        return
                    }
                    self.recovery.recordHealthyTick()
                    self.reconnect.recordHealthyTick()
                }
            }
            refreshAudio()
        }
    }

    init(startImmediately: Bool = true) {
        let defaults = UserDefaults.standard
        let savedVolume = defaults.object(forKey: "lastHDMIVolume") as? Double
        let savedMuted = defaults.bool(forKey: "lastHDMIMuted")
        let savedAudio = savedVolume.map { SavedAudioState(volume: $0, muted: savedMuted) }
        reconnect = HDMIReconnectPolicy(rememberedUID: defaults.string(forKey: "lastHDMIOutputUID"),
                                        savedAudio: savedAudio)
        guard startImmediately else { return }
        if let rememberedUID = reconnect.rememberedUID, !defaults.bool(forKey: "hdmiStopped") {
            let candidates = AudioOutputControl.compatibleOutputs { FNAlive($0) && FNCompatible($0) }
            if !candidates.contains(where: { $0.uid == rememberedUID }) {
                reconnect.noteDisconnected()
            } else if autoReconnectHDMI, AudioOutputControl.currentOutput()?.uid == rememberedUID {
                // Launched with the remembered display already selected: bridge it like a reconnect, no click needed.
                reconnect.noteDisconnected()
            }
        }
        refresh()
        if mirrorKeys && AXIsProcessTrusted() {
            startBrightnessKeyMirroring()
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(displaysDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.addObserver(
            self,
            selector: #selector(systemWillSleep),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        workspaceCenter.addObserver(
            self,
            selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    deinit {
        audioRefresh?.cancel()
        reconnectTask?.cancel()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func displaysDidChange() {
        Task { @MainActor in refresh() }
    }

    @objc private func systemWillSleep() {
        Task { @MainActor in
            guard !shuttingDown else { return }
            cancelReconnectTask()
            if bridging {
                reconnect.updateSavedAudio(volume: outputVolume, muted: nativeMute == true)
                persistReconnectState()
            }
            reconnect.noteSleep(activeSession: bridging || reconnect.waitingForReconnect)
        }
    }

    @objc private func systemDidWake() {
        Task { @MainActor in
            guard !shuttingDown, autoReconnectHDMI else { return }
            if reconnect.noteWake() {
                scheduleReconnectAttempt()
            }
        }
    }

    private func attemptReconnectIfReady(candidates: [AudioOutputControl.CompatibleOutput],
                                         currentIsBluetooth: Bool) -> Bool {
        guard autoReconnectHDMI, !shuttingDown, !bridging, !starting, !stopping,
              let uid = reconnect.rememberedUID,
              reconnect.shouldReconnect(
                  enabled: autoReconnectHDMI,
                  candidateUIDs: candidates.map(\.uid),
                  currentIsBluetooth: currentIsBluetooth,
                  micAuthorized: micStatus == .authorized,
                  driverInstalled: driverInstalled
              ),
              let match = candidates.first(where: { $0.uid == uid }) else {
            return false
        }
        cancelReconnectTask()
        recovery.userStarted()
        autoBridgeAttempted = false
        startBridge(for: match.id, name: match.name, uid: match.uid, isAutoReconnect: true)
        return true
    }

    private func scheduleReconnectAttempt() {
        guard autoReconnectHDMI, !shuttingDown, !bridging, !starting, !stopping,
              reconnect.waitingForReconnect, !reconnect.manualOverride,
              reconnect.attempts < HDMIReconnectPolicy.maxAttempts,
              reconnectTask == nil else { return }
        reconnectTask = Task { [weak self] in
            defer { self?.reconnectTask = nil }
            for _ in 0..<16 {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self, !self.shuttingDown else { return }
                guard self.autoReconnectHDMI, self.reconnect.waitingForReconnect,
                      !self.reconnect.manualOverride, !self.bridging, !self.starting, !self.stopping else {
                    return
                }
                let defaultDevice = FNDefault()
                if AudioOutputControl.isBluetoothOutput(defaultDevice) { return }
                self.driverInstalled = FNVirtual() != 0
                self.micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
                let candidates = AudioOutputControl.compatibleOutputs { FNAlive($0) && FNCompatible($0) }
                if self.attemptReconnectIfReady(candidates: candidates, currentIsBluetooth: false) {
                    return
                }
            }
        }
    }

    func refresh() {
        guard !shuttingDown else { return }
        refreshAudio()
        let infos = displayDiscovery.allDisplays()
        if displays.isEmpty {
            displays = infos.map {
                DisplayControl(id: $0.displayID, name: $0.name, isBuiltIn: $0.isBuiltin,
                               brightness: 1, brightnessMode: .unavailable, brightnessMessage: "Checking controls…")
            }
        }
        refreshTask?.cancel()
        let brightnessAtStart = brightnessRevisions
        let levelsAtStart = levelRevisions
        refreshTask = Task { [weak self, hardware] in
            guard !Task.isCancelled else { return }
            var detected = await hardware.discoverDisplays(infos)
            // A monitor that has worked over DDC may not answer right after it reappears.
            let seen = Set((self?.displays ?? []).filter { $0.brightnessMode != .unavailable }.map(\.id))
            for _ in 0..<2 where self?.awaitingDDC(detected, seen: seen) == true {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                detected = await hardware.discoverDisplays(infos)
            }
            guard !Task.isCancelled else { return }
            guard let self else { return }
            let ids = Set(detected.map(\.id))
            for id in Array(pendingBrightness.keys) where !ids.contains(id) {
                cancelBrightness(id)
            }
            for control in Array(pendingLevels.keys) where !ids.contains(control.id) {
                pendingLevels.removeValue(forKey: control)?.cancel()
                acceptedLevels[control] = nil
            }
            displays = detected.map { info in
                guard let edit = displays.first(where: { $0.id == info.id }) else { return info }
                let id = info.id
                @MainActor func levelEdit(_ feature: DDCMonitorController.Feature) -> RefreshEdit {
                    let control = DDCControl(id: id, feature: feature)
                    return RefreshEdit(pending: pendingLevels[control] != nil,
                        start: levelsAtStart[control]?.current, current: levelRevisions[control]?.current)
                }
                return info.merging(edit,
                    brightness: RefreshEdit(pending: pendingBrightness[id] != nil,
                        start: brightnessAtStart[id]?.current, current: brightnessRevisions[id]?.current),
                    contrast: levelEdit(.contrast), speaker: levelEdit(.speaker))
            }
            restoreLevels(for: displays.filter { !seen.contains($0.id) })
            for d in displays where d.brightnessMode == .hardware {
                if let key = memoryID(d.id) { memory.rememberDDC(for: key) }
            }
            // macOS resets the colors a few seconds after a display reconnects, undoing software dimming.
            // shortcut: re-applies for 10s (reset seen at 4-5s); watch the color table if some monitor resets later.
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                await hardware.reapplyDimming()
            }
        }
    }

    private func memoryID(_ id: CGDirectDisplayID) -> String? {
        guard restoreDisplayLevels, let d = displays.first(where: { $0.id == id }), !d.isBuiltIn else { return nil }
        return DisplayMemory.identity(of: id, among: displays.map(\.id))
    }

    private func awaitingDDC(_ detected: [DisplayControl], seen: Set<CGDirectDisplayID>) -> Bool {
        restoreDisplayLevels && detected.contains { d in
            !d.isBuiltIn && !seen.contains(d.id) && DisplayMemory.identity(of: d.id, among: detected.map(\.id))
                .map { memory.needsDDC($0, mode: d.brightnessMode) } == true
        }
    }

    /// Re-applies saved levels to displays that just appeared (plugged in or first scan).
    private func restoreLevels(for fresh: [DisplayControl]) {
        for d in fresh {
            guard let key = memoryID(d.id), let saved = memory.levels(for: key) else { continue }
            // Restoring while DDC is not answering would dim the picture on top of the backlight.
            if let b = saved.brightness, d.brightnessSupported, !memory.needsDDC(key, mode: d.brightnessMode), abs(b - d.brightness) > 0.01 {
                updateBrightness(b, for: d.id)
            }
            if let v = saved.volume, let current = d.speakerVolume, abs(v - current) > 0.01 {
                setSpeakerVolume(v, for: d.id)
            }
        }
    }

    private var shuttingDown = false
    private var startup: Task<OSStatus, Never>?

    func shutdown() async {
        shuttingDown = true
        if bridging {
            reconnect.updateSavedAudio(volume: outputVolume, muted: nativeMute == true)
            persistReconnectState()
        }
        cancelReconnectTask()
        watchdog?.cancel()
        observation = nil
        mediaKeys.stop()
        audioRefresh?.cancel()
        refreshTask?.cancel()
        for id in Array(pendingBrightness.keys) { cancelBrightness(id) }
        for task in pendingLevels.values { task.cancel() }
        if let startup { _ = await startup.value }
        _ = await bridge.stop(quitUID: sessionUID)
        await hardware.restoreSoftwareDimming()
    }

    private func stopBridge(interrupted: Bool = false, userInitiated: Bool = false) {
        guard !stopping else { return }
        if userInitiated {
            cancelReconnectTask()
            recovery.userDidStop()
            reconnect.noteManualOverride()
        } else if interrupted && !FNAlive(lastPhysicalDevice) {
            reconnect.noteDisconnected()
        }
        // Only the bounded watchdog retry may restart an interrupted bridge.
        if interrupted {
            autoBridgeAttempted = true
        }
        watchdog?.cancel()
        stopping = true
        bridging = false
        let recoverTarget = lastPhysicalDevice
        let recoverName = destination
        let recoverUID = sessionUID ?? ""
        Task {
            let restored = await bridge.stop(interrupted: interrupted)
            stopping = false
            guard !shuttingDown else { return }
            let loopID = FNVirtual()
            let ready = loopID != 0 && FNDefault() == loopID && FNAlive(recoverTarget) && FNCompatible(recoverTarget)
            if recovery.shouldAutoRecover(interrupted: interrupted, deviceReady: ready, micAuthorized: micStatus == .authorized) {
                startBridge(for: recoverTarget, name: recoverName, uid: recoverUID, isRecovery: true)
                return
            }
            refreshAudio()
            if !restored {
                audioMessage = "Could not restore playback. Choose a physical output in Sound Settings."
            } else if interrupted && FNDefault() == FNVirtual() {
                audioMessage = "Display playback stopped. Check the connection and enable volume again."
            }
        }
    }

    func refreshPermissions() {
        guard !shuttingDown else { return }
        let previous = micStatus
        let updated = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus != updated { micStatus = updated }
        if previous != .authorized && updated == .authorized && !starting {
            refreshAudio()
        }
    }

    func refreshAudio() {
        guard !shuttingDown else { return }
        let virtualID = FNVirtual()
        driverInstalled = virtualID != 0
        outputDevices = AudioOutputControl.availableOutputs(excluding: virtualID)
        micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        let device = FNDefault()
        activeOutputID = bridging ? lastPhysicalDevice : device
        if bridging && device != virtualID {
            let targetAlive = FNAlive(lastPhysicalDevice)
            let isManual = targetAlive && device != 0
            stopBridge(interrupted: !isManual, userInitiated: isManual)
            return
        }
        if observation?.device != device {
            outputUID = ""
            nativeMute = nil
            observation = OutputObservation(device: device) { [weak self] in
                self?.scheduleAudioRefresh()
            }
        }
        if device != 0 && !bridging && device == FNVirtual() {
            let candidates = AudioOutputControl.compatibleOutputs { FNCompatible($0) }
            availableDestinations = candidates
            let resolved = BridgeDestination.resolve(
                candidates: candidates.map { BridgeCandidate(uid: $0.uid, name: $0.name) },
                rememberedUID: reconnect.rememberedUID
            ).flatMap { match in candidates.first(where: { $0.uid == match.uid }) }
            resolvedVirtualDestination = resolved
            canControlOutput = false
            outputName = "FaderNest HDMI"
            if let resolved {
                compatible = true
                if micStatus == .authorized && !starting && !stopping && !recovery.userStopped && !autoBridgeAttempted {
                    autoBridgeAttempted = true
                    startBridge(for: resolved.id, name: resolved.name, uid: resolved.uid)
                    return
                }
                routeStatus = "Ready to bridge → \(resolved.name)"
                audioMessage = "Click Enable HDMI volume to forward audio to \(resolved.name)."
            } else if candidates.count > 1 {
                compatible = false
                routeStatus = "Multiple displays found"
                audioMessage = "Pick which monitor should receive FaderNest HDMI audio."
            } else {
                compatible = false
                routeStatus = "No compatible display"
                audioMessage = "Connect a 48 kHz stereo HDMI/DisplayPort display or choose another output in Sound Settings."
            }
            return
        }
        availableDestinations = []
        resolvedVirtualDestination = nil
        if !bridging && !(device != 0 && device == virtualID) {
            let candidates = AudioOutputControl.compatibleOutputs { FNAlive($0) && FNCompatible($0) }
            let currentIsBluetooth = AudioOutputControl.isBluetoothOutput(device)
            let currentIsBuiltIn = AudioOutputControl.isBuiltInOutput(device)
            let rememberedAlive = reconnect.rememberedUID.map { uid in
                candidates.contains(where: { $0.uid == uid })
            } ?? false
            if attemptReconnectIfReady(candidates: candidates, currentIsBluetooth: currentIsBluetooth) {
                return
            }
            reconnect.observeExternalRoute(
                isVirtual: false,
                isBuiltIn: currentIsBuiltIn,
                isBluetooth: currentIsBluetooth,
                rememberedAlive: rememberedAlive,
                isBridging: bridging,
                isTransitioning: starting || stopping || recoveringBridge
            )
            if reconnect.waitingForReconnect && !rememberedAlive && autoReconnectHDMI &&
                !reconnect.manualOverride && !currentIsBluetooth && !starting && !stopping {
                scheduleReconnectAttempt()
            }
        }
        if recovery.observeRoute(isVirtual: device != 0 && device == FNVirtual(),
                                 isBridging: bridging,
                                 isRecovering: recoveringBridge || stopping) {
            autoBridgeAttempted = false
            sessionUID = nil
        }
        if let info = AudioOutputControl.currentOutput() {
            outputUID = info.uid
            if nativeMute != info.muted { nativeMute = info.muted }
            if outputName != info.name { outputName = info.name }
            if let level = info.volume {
                if outputVolume != Double(level) { outputVolume = Double(level) }
                remembered[outputUID, default: MuteMemory()].remember(outputVolume)
            }
            if bridging && device == virtualID {
                let latest = SavedAudioState(volume: outputVolume, muted: nativeMute == true)
                if reconnect.savedAudio != latest {
                    reconnect.updateSavedAudio(volume: latest.volume, muted: latest.muted)
                    persistReconnectState()
                }
            }
            let writable = info.canSetVolume && info.volume != nil
            if canControlOutput != writable { canControlOutput = writable }
            let supported = !writable && FNCompatible(device)
            if compatible != supported { compatible = supported }
            routeStatus = writable ? "Adjustable output" : supported ? "Physical display" : "Unsupported output"
            let message = writable ? nil : supported
                ? "Uses a virtual input for playback. Apps with input access can capture this mix."
                : "Software volume needs a single 48 kHz stereo HDMI or DisplayPort stream with no input."

            if audioMessage != message { audioMessage = message }
        } else {
            compatible = false
            outputName = "No output device"
            routeStatus = "No output"
            audioMessage = "Connect an audio output device to control its volume."
            canControlOutput = false
        }
    }

    func setBrightness(_ value: Double, for displayID: CGDirectDisplayID) {
        guard displays.contains(where: { $0.id == displayID }) else { return }
        let value = ControlValuePolicy.clamp(value)
        if linksBrightness {
            for target in displays where target.brightnessSupported {
                updateBrightness(value, for: target.id)
            }
        } else {
            updateBrightness(value, for: displayID)
        }
    }

    private func cancelBrightness(_ displayID: CGDirectDisplayID) {
        pendingBrightness.removeValue(forKey: displayID)?.cancel()
        pendingBrightnessValue.removeValue(forKey: displayID)
        brightnessWorkerGeneration.removeValue(forKey: displayID)
    }

    private func updateBrightness(_ value: Double, for displayID: CGDirectDisplayID, resetOnly: Bool = false) {
        guard let index = displays.firstIndex(where: { $0.id == displayID }) else { return }
        displays[index].brightness = value
        if let key = memoryID(displayID) {
            // For a DDC monitor that is not answering, 100% would later be restored to its backlight: save nothing.
            if resetOnly && memory.needsDDC(key, mode: displays[index].brightnessMode) {
                memory.forgetBrightness(for: key)
            } else {
                memory.remember(brightness: value, for: key)
            }
        }
        var revisionState = brightnessRevisions[displayID, default: DebounceRevision()]
        let revision = revisionState.issue()
        brightnessRevisions[displayID] = revisionState
        pendingBrightnessValue[displayID] = (value, resetOnly, revision)
        guard pendingBrightness[displayID] == nil else { return }
        nextBrightnessGeneration &+= 1
        let generation = nextBrightnessGeneration
        brightnessWorkerGeneration[displayID] = generation
        // Throttled worker: writes at most every 75 ms while dragging and always commits the latest value.
        pendingBrightness[displayID] = Task { [hardware] in
            while !Task.isCancelled,
                  let request = pendingBrightnessValue.removeValue(forKey: displayID) {
                try? await Task.sleep(for: .milliseconds(75))
                guard !Task.isCancelled else { break }
                let latest = pendingBrightnessValue.removeValue(forKey: displayID) ?? request
                let result = await hardware.setBrightness(latest.value, displayID: displayID, resetOnly: latest.resetOnly)
                guard !Task.isCancelled else { break }
                guard brightnessRevisions[displayID]?.accepts(latest.revision) == true,
                      let index = displays.firstIndex(where: { $0.id == displayID }) else { continue }
                displays[index].brightness = result.value
                displays[index].brightnessMode = result.mode
                displays[index].brightnessMessage = result.message
            }
            if brightnessWorkerGeneration[displayID] == generation {
                pendingBrightness[displayID] = nil
                pendingBrightnessValue[displayID] = nil
                brightnessWorkerGeneration[displayID] = nil
            }
        }
    }

    func setContrast(_ value: Double, for displayID: CGDirectDisplayID) {
        // At 0% some monitors go too dark to find the slider again.
        setLevel(max(0.1, value), .contrast, \.contrast, for: displayID)
    }

    func setSpeakerVolume(_ value: Double, for displayID: CGDirectDisplayID) {
        guard setLevel(value, .speaker, \.speakerVolume, for: displayID), let key = memoryID(displayID) else { return }
        memory.remember(volume: ControlValuePolicy.clamp(value), for: key)
    }

    @discardableResult
    private func setLevel(_ value: Double, _ feature: DDCMonitorController.Feature,
                          _ level: WritableKeyPath<DisplayControl, Double?>, for displayID: CGDirectDisplayID) -> Bool {
        guard let index = displays.firstIndex(where: { $0.id == displayID }), displays[index][keyPath: level] != nil else { return false }
        let control = DDCControl(id: displayID, feature: feature)
        let value = ControlValuePolicy.clamp(value)
        // Last level the monitor accepted; a drag must not roll back to an unsent slider position.
        let previous = acceptedLevels[control] ?? displays[index][keyPath: level]
        acceptedLevels[control] = previous
        displays[index][keyPath: level] = value
        pendingLevels[control]?.cancel()
        var revisionState = levelRevisions[control, default: DebounceRevision()]
        let revision = revisionState.issue()
        levelRevisions[control] = revisionState
        pendingLevels[control] = Task { [hardware] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, levelRevisions[control]?.accepts(revision) == true else { return }
            let succeeded = await hardware.setLevel(value, feature: feature, displayID: displayID)
            guard !Task.isCancelled, levelRevisions[control]?.accepts(revision) == true,
                  let index = displays.firstIndex(where: { $0.id == displayID }) else { return }
            pendingLevels[control] = nil
            acceptedLevels[control] = nil
            if !succeeded { displays[index][keyPath: level] = previous }
            if feature == .contrast {
                displays[index].contrastMessage = succeeded ? nil : "Could not set contrast. Check the connection and try again."
            } else {
                displays[index].speakerVolumeMessage = succeeded ? nil : "Could not set monitor volume. Check the connection and try again."
                displays[index].speakerWriteFailed = !succeeded
            }
        }
        return true
    }

    func setOutputVolume(_ value: Double) {
        let value = ControlValuePolicy.clamp(value)
        guard observation?.device == FNDefault(), AudioOutputControl.setVolume(Float(value)) else {
            refreshAudio()
            audioMessage = "Could not apply volume or unmute this output."
            return
        }
        if value > 0 && nativeMute == true { nativeMute = false }
        outputVolume = value
        remembered[outputUID, default: MuteMemory()].remember(value)
        if bridging {
            reconnect.updateSavedAudio(volume: value, muted: nativeMute == true)
            persistReconnectState()
        }
        canControlOutput = true
        audioMessage = nil
    }

    func toggleMute() {
        guard canControlOutput, let device = observation?.device else { return }
        switch MuteAction.decide(volume: outputVolume, nativeMute: nativeMute) {
        case .native(let mute):
            if AudioOutputControl.setMute(mute, device: device) {
                if bridging {
                    reconnect.updateSavedAudio(volume: outputVolume, muted: mute)
                    persistReconnectState()
                }
                refreshAudio()
            } else if mute {
                setOutputVolume(0)
            } else {
                audioMessage = "This device could not be unmuted. Check Sound Settings."
            }
        case .silence:
            setOutputVolume(0)
        case .restore:
            setOutputVolume(remembered[outputUID, default: MuteMemory()].restoreVolume)
        }
    }

    func checkKeyAccess() {
        guard !shuttingDown else { return }
        if mirrorKeys && AXIsProcessTrusted() {
            startBrightnessKeyMirroring()
        } else if isKeyMirroringEnabled {
            mediaKeys.stop()
            isKeyMirroringEnabled = false
            keyMessage = "Allow FaderNest in Accessibility to mirror brightness keys."
        }
    }

    func enableBrightnessKeyMirroring() {
        mirrorKeys = true
        guard !AXIsProcessTrusted() else { checkKeyAccess(); return }
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        keyMessage = "Enable FaderNest in Accessibility, then reopen this menu."
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func startBrightnessKeyMirroring() {
        guard !isKeyMirroringEnabled else { return }
        mediaKeys.start { [weak self] step in
            Task { @MainActor in
                guard let self else { return }
                guard self.isKeyMirroringEnabled else { return }
                self.adjustExternal(step)
            }
        }
        guard mediaKeys.isActive else {
            keyMessage = "Could not monitor keys. Check Accessibility and try again."
            return
        }
        isKeyMirroringEnabled = true
        keyMessage = "Mac brightness keys mirror to supported external displays."
    }
}

// One serial executor owns all mutations of the process-wide aggregate and IOProc.
private actor PlaybackBridge {
    static let shared = PlaybackBridge()
    private init() {}
    private let queue = DispatchSerialQueue(label: "com.fadernest.playback")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    private var activeTarget: AudioDeviceID = 0

    func start(_ target: AudioDeviceID, expectedDefault: AudioDeviceID) -> OSStatus {
        let status = FNStart(target, expectedDefault)
        if status == 0 { activeTarget = target }
        return status
    }

    func stop(interrupted: Bool = false, quitUID: String? = nil) -> Bool {
        if activeTarget == 0, let quitUID, FNDefault() != 0, FNDefault() == FNVirtual() {
            let outputs = AudioOutputControl.compatibleOutputs { FNAlive($0) && FNCompatible($0) }
            let match = RecoveryPolicy.quitDestination(uid: quitUID, candidates: outputs.map(\.uid))
            let target = match.map { outputs[$0].id } ?? AudioOutputControl.builtInOutput() ?? 0
            return FNStop(target) && target != 0
        }
        defer { activeTarget = 0 }
        let alive = FNAlive(activeTarget)
        let destination = RecoveryPolicy.stopDestination(
            target: activeTarget, alive: alive, interrupted: interrupted,
            fallback: { AudioOutputControl.builtInOutput() ?? 0 })
        guard FNStop(destination) else { return false }
        if activeTarget == 0 || alive { return true }
        let selected = FNDefault()
        return selected != 0 && selected != FNVirtual() && selected != activeTarget
    }
    func healthy() -> Bool { FNHealthy() }
}
