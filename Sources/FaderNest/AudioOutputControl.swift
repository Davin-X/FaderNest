import AudioBridge
import CoreAudio
import Foundation

enum AudioOutputControl {
    struct OutputInfo {
        let uid: String
        let name: String
        let volume: Float?
        let canSetVolume: Bool
        let muted: Bool?
    }

    struct CompatibleOutput: Identifiable, Equatable {
        let id: AudioDeviceID
        let uid: String
        let name: String
    }

    private static func devices() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return [] }
        return Array(devices.prefix(Int(size) / MemoryLayout<AudioDeviceID>.size))
    }

    private static func canBeDefaultOutput(_ device: AudioDeviceID) -> Bool {
        var output = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceCanBeDefaultDevice,
                                                mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
        var selectable: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &output, 0, nil, &size, &selectable) == noErr && selectable != 0
    }

    private static func transportType(_ device: AudioDeviceID) -> UInt32? {
        guard device != 0 else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var type: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &type) == noErr ? type : nil
    }

    static func isBuiltInOutput(_ device: AudioDeviceID) -> Bool {
        transportType(device) == kAudioDeviceTransportTypeBuiltIn
    }

    static func isBluetoothOutput(_ device: AudioDeviceID) -> Bool {
        guard let type = transportType(device) else { return false }
        return type == kAudioDeviceTransportTypeBluetooth || type == kAudioDeviceTransportTypeBluetoothLE
    }

    static func builtInOutput() -> AudioDeviceID? {
        devices().first { device in
            isBuiltInOutput(device) && FNAlive(device) && canBeDefaultOutput(device)
        }
    }

    static func availableOutputs(excluding virtualID: AudioDeviceID) -> [CompatibleOutput] {
        devices().filter { device in
            device != virtualID && FNAlive(device) && canBeDefaultOutput(device)
        }.compactMap { device in
            guard let uid = deviceString(device, selector: kAudioDevicePropertyDeviceUID), !uid.isEmpty else { return nil }
            let name = deviceString(device, selector: kAudioObjectPropertyName) ?? "Audio output"
            return CompatibleOutput(id: device, uid: uid, name: name)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func setDefaultOutput(_ device: AudioDeviceID) -> Bool {
        guard device != 0, FNAlive(device), canBeDefaultOutput(device) else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var target = device
        return AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &target
        ) == noErr
    }

    static func compatibleOutputs(filter: (AudioDeviceID) -> Bool) -> [CompatibleOutput] {
        devices().filter(filter).compactMap { device in
            guard let uid = deviceString(device, selector: kAudioDevicePropertyDeviceUID), !uid.isEmpty else { return nil }
            let name = deviceString(device, selector: kAudioObjectPropertyName) ?? "Audio output"
            return CompatibleOutput(id: device, uid: uid, name: name)
        }
    }

    static func currentOutput() -> OutputInfo? {
        guard let device = defaultOutputDevice() else { return nil }
        let writableElements = writableVolumeElements(device)
        return OutputInfo(
            uid: deviceString(device, selector: kAudioDevicePropertyDeviceUID) ?? "",
            name: deviceString(device, selector: kAudioObjectPropertyName) ?? "Audio output",
            volume: readVolume(device, elements: writableElements),
            canSetVolume: !writableElements.isEmpty,
            muted: muteState(device)
        )
    }

    private static var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                   mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
    }

    private static func muteState(_ device: AudioDeviceID) -> Bool? {
        var address = muteAddress
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value != 0
    }

    private static func writeMute(_ muted: Bool, device: AudioDeviceID) -> Bool {
        var address = muteAddress
        var value: UInt32 = muted ? 1 : 0
        return AudioObjectHasProperty(device, &address) &&
            AudioObjectSetPropertyData(device, &address, 0, nil,
                                       UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    static func setMute(_ muted: Bool, device: AudioDeviceID) -> Bool {
        guard device == defaultOutputDevice() else { return false }
        return writeMute(muted, device: device)
    }

    private static func writeVolume(_ value: Float, device: AudioDeviceID) -> Bool {
        let clamped = Float(ControlValuePolicy.clamp(Double(value)))
        let elements = writableVolumeElements(device)
        guard !elements.isEmpty else { return false }
        let levels = elements.compactMap { readVolume(device, elements: [$0]) }
        guard levels.count == elements.count else { return false }
        let scaled = ControlValuePolicy.scaledLevels(levels, target: clamped)
        for (index, element) in elements.enumerated() {
            var address = volumeAddress(element)
            var scalar = scaled[index]
            guard AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float>.size), &scalar) == noErr else { return false }
        }
        return true
    }

    static func setVolume(_ value: Float) -> Bool {
        guard let device = defaultOutputDevice(), writeVolume(value, device: device) else { return false }
        return value <= 0 || muteState(device) != true || writeMute(false, device: device)
    }

    /// Stage saved gain/mute on the virtual device before routing audio to it to prevent full-volume bursts.
    static func applyVirtualState(volume: Float, muted: Bool, virtualID: AudioDeviceID) {
        guard virtualID != 0, FNAlive(virtualID) else { return }
        let didMute = muted && writeMute(true, device: virtualID)
        let targetVolume = (muted && !didMute) ? 0 : volume
        _ = writeVolume(targetVolume, device: virtualID)
        if !muted && muteState(virtualID) == true {
            _ = writeMute(false, device: virtualID)
        }
    }

    private static func writableVolumeElements(_ device: AudioDeviceID) -> [UInt32] {
        let elements = [kAudioObjectPropertyElementMain, UInt32(1), UInt32(2)].filter { element in
            var address = volumeAddress(element)
            guard AudioObjectHasProperty(device, &address) else { return false }
            var settable: DarwinBoolean = false
            return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
        }
        return elements.contains(0) ? [0] : elements
    }

    private static func readVolume(_ device: AudioDeviceID, elements: [UInt32]) -> Float? {
        var peak: Float?
        for element in elements {
            var address = volumeAddress(element)
            var value: Float = 0
            var size = UInt32(MemoryLayout<Float>.size)
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr { peak = max(peak ?? 0, value) }
        }
        return peak
    }

    private static func volumeAddress(_ element: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        ) == noErr, device != kAudioObjectUnknown else { return nil }
        return device
    }

    private static func deviceString(_ device: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr,
              let name else { return nil }
        return name.takeRetainedValue() as String
    }
}

/// CoreAudio retains the listener block until it is removed with the same queue.
final class OutputObservation {
    private var registrations: [(AudioObjectID, AudioObjectPropertyAddress)] = []
    private let listener: AudioObjectPropertyListenerBlock
    let device: AudioDeviceID

    init(device: AudioDeviceID, changed: @escaping @MainActor @Sendable () -> Void) {
        self.device = device
        listener = { _, _ in
            DispatchQueue.main.async { changed() }
        }
        observe(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                kAudioObjectPropertyScopeGlobal, 0)
        observe(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices,
                kAudioObjectPropertyScopeGlobal, 0)
        if device != 0 {
            observe(device, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, 0)
            for channel: UInt32 in [0, 1, 2] {
                observe(device, kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, channel)
            }
        }
    }

    private func observe(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                         _ scope: AudioObjectPropertyScope, _ element: UInt32) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        if AudioObjectHasProperty(id, &address),
           AudioObjectAddPropertyListenerBlock(id, &address, .main, listener) == noErr {
            registrations.append((id, address))
        }
    }

    deinit {
        for (id, property) in registrations {
            var address = property
            AudioObjectRemovePropertyListenerBlock(id, &address, .main, listener)
        }
    }
}
