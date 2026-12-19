import CoreAudio
import Foundation

enum AudioOutputControl {
    struct OutputInfo {
        let name: String
        let volume: Float?
        let canSetVolume: Bool
    }

    static func currentOutput() -> OutputInfo? {
        guard let device = defaultOutputDevice() else { return nil }
        let writableElements = writableVolumeElements(device)
        return OutputInfo(
            name: deviceName(device),
            volume: readVolume(device, elements: writableElements),
            canSetVolume: !writableElements.isEmpty
        )
    }

    static func setVolume(_ value: Float) -> Bool {
        guard let device = defaultOutputDevice() else { return false }
        let clamped = Float(ControlValuePolicy.clamp(Double(value)))
        var changed = false
        for element in writableVolumeElements(device) {
            var address = volumeAddress(element)
            var scalar = clamped
            if AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float>.size), &scalar) == noErr {
                changed = true
            }
        }
        return changed
    }

    private static func writableVolumeElements(_ device: AudioDeviceID) -> [UInt32] {
        [kAudioObjectPropertyElementMain, UInt32(1), UInt32(2)].filter { element in
            var address = volumeAddress(element)
            guard AudioObjectHasProperty(device, &address) else { return false }
            var settable: DarwinBoolean = false
            return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
        }
    }

    private static func readVolume(_ device: AudioDeviceID, elements: [UInt32]) -> Float? {
        for element in elements {
            var address = volumeAddress(element)
            guard AudioObjectHasProperty(device, &address) else { continue }
            var value: Float = 0
            var size = UInt32(MemoryLayout<Float>.size)
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr { return value }
        }
        return nil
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

    private static func deviceName(_ device: AudioDeviceID) -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr,
              let name else { return "Audio output" }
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
        if device != 0 {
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
