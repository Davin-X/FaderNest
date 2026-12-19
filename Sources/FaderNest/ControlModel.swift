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
    var speakerVolume: Double?
    var brightnessMessage: String?
    var speakerVolumeMessage: String?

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

    func adjustExternal(_ direction: Double) {
        for display in displays where !display.isBuiltIn && display.brightnessSupported {
            updateBrightness(ControlValuePolicy.clamp(display.brightness + step * direction), for: display.id)
        }
    }

    private let hardware = DisplayHardwareController()
    private let displayDiscovery = SystemDisplayBrightnessBackend()
    private let mediaKeys = MediaKeyMonitor()
    private var refreshTask: Task<Void, Never>?
    private var pendingBrightness: [CGDirectDisplayID: Task<Void, Never>] = [:]
    private var pendingSpeakerVolume: [CGDirectDisplayID: Task<Void, Never>] = [:]
    private var brightnessRevisions: [CGDirectDisplayID: DebounceRevision] = [:]
    private var speakerRevisions: [CGDirectDisplayID: DebounceRevision] = [:]
    private var muteMemory = MuteMemory()

    @Published private(set) var bridging = false
    @Published private(set) var starting = false
    @Published private(set) var hasOutput = false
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

    func toggleBridge() {
        guard !shuttingDown, !starting else { return }
        if bridging {
            FNStop()
            bridging = false
            refreshAudio()
            return
        }
        let target = FNDefault()
        destination = outputName
        guard FNVirtual() != 0 else {
            audioMessage = "Install FaderNestAudio.pkg and restart your Mac first."
            return
        }
        starting = true
        Task {
            defer { starting = false }
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                audioMessage = "Allow Microphone access for the virtual input in Privacy & Security."
                return
            }
            guard !shuttingDown else { return }
            let work = Task.detached { FNStart(target) }
            startup = work
            let status = await work.value
            startup = nil
            guard !shuttingDown else { return }
            guard status == 0 else {
                audioMessage = status == -3 ? "Select a stereo HDMI output at 48 kHz in Audio MIDI Setup." :
                    "Could not start HDMI playback (\(status)). Check the selected device and driver."
                return
            }
            bridging = true
            refreshAudio()
        }
    }

    init() {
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
    }

    deinit {
        audioRefresh?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func displaysDidChange() {
        Task { @MainActor in refresh() }
    }

    func refresh() {
        guard !shuttingDown else { return }
        refreshAudio()
        let infos = displayDiscovery.allDisplays()
        refreshTask?.cancel()
        refreshTask = Task { [weak self, hardware] in
            let detected = await hardware.discoverDisplays(infos)
            guard !Task.isCancelled else { return }
            self?.displays = detected
        }
    }

    private var shuttingDown = false
    private var startup: Task<OSStatus, Never>?

    func shutdown() async {
        shuttingDown = true
        observation = nil
        mediaKeys.stop()
        audioRefresh?.cancel()
        refreshTask?.cancel()
        for task in pendingBrightness.values { task.cancel() }
        for task in pendingSpeakerVolume.values { task.cancel() }
        if let startup { _ = await startup.value }
        await Task.detached { FNStop() }.value
        await hardware.restoreSoftwareDimming()
    }

    func refreshAudio() {
        let device = FNDefault()
        if bridging && device != FNVirtual() {
            FNStop()
            bridging = false
        }
        if observation?.device != device {
            observation = OutputObservation(device: device) { [weak self] in
                self?.scheduleAudioRefresh()
            }
        }
        if hasOutput != (device != 0) { hasOutput = device != 0 }
        if let info = AudioOutputControl.currentOutput() {
            if outputName != info.name { outputName = info.name }
            if let level = info.volume {
                if outputVolume != Double(level) { outputVolume = Double(level) }
                muteMemory.remember(outputVolume)
            }
            let writable = info.canSetVolume && info.volume != nil
            if canControlOutput != writable { canControlOutput = writable }
            let message = writable ? nil : "This output has fixed volume."
            if audioMessage != message { audioMessage = message }
        } else {
            outputName = "No output device"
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

    private func updateBrightness(_ value: Double, for displayID: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == displayID }) else { return }
        displays[index].brightness = value
        pendingBrightness[displayID]?.cancel()
        var revisionState = brightnessRevisions[displayID, default: DebounceRevision()]
        let revision = revisionState.issue()
        brightnessRevisions[displayID] = revisionState
        pendingBrightness[displayID] = Task { [hardware] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, brightnessRevisions[displayID]?.accepts(revision) == true else { return }
            let result = await hardware.setBrightness(value, displayID: displayID)
            guard !Task.isCancelled, brightnessRevisions[displayID]?.accepts(revision) == true else { return }
            guard let index = displays.firstIndex(where: { $0.id == displayID }) else { return }
            displays[index].brightness = result.value
            displays[index].brightnessMode = result.mode
            displays[index].brightnessMessage = result.message
        }
    }

    func setSpeakerVolume(_ value: Double, for displayID: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == displayID }), displays[index].speakerVolume != nil else { return }
        let value = ControlValuePolicy.clamp(value)
        displays[index].speakerVolume = value
        pendingSpeakerVolume[displayID]?.cancel()
        var revisionState = speakerRevisions[displayID, default: DebounceRevision()]
        let revision = revisionState.issue()
        speakerRevisions[displayID] = revisionState
        pendingSpeakerVolume[displayID] = Task { [hardware] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, speakerRevisions[displayID]?.accepts(revision) == true else { return }
            let succeeded = await hardware.setSpeakerVolume(value, displayID: displayID)
            guard !Task.isCancelled, speakerRevisions[displayID]?.accepts(revision) == true,
                  let index = displays.firstIndex(where: { $0.id == displayID }) else { return }
            if !succeeded { displays[index].speakerVolume = nil }
        }
    }

    func setOutputVolume(_ value: Double) {
        let value = ControlValuePolicy.clamp(value)
        guard AudioOutputControl.setVolume(Float(value)) else {
            canControlOutput = false
            audioMessage = "This output does not accept system volume changes."
            return
        }
        outputVolume = value
        muteMemory.remember(value)
        canControlOutput = true
        audioMessage = nil
    }

    func toggleMute() {
        if outputVolume > 0 {
            setOutputVolume(0)
        } else {
            setOutputVolume(muteMemory.restoreVolume)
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
