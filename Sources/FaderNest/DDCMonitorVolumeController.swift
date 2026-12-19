import CoreGraphics
import Foundation
import IOKit

/// Reads and writes the DDC/CI speaker-volume feature (VCP 0x62) on external displays.
/// Uses Apple's IOAVService I2C bridge, the same Apple Silicon path used by the brightness backend.
final class DDCMonitorVolumeController: @unchecked Sendable {
    private typealias ServiceRef = CFTypeRef
    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias I2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static let feature: UInt8 = 0x62
    private let lock = NSLock()
    private var maximumByDisplay: [CGDirectDisplayID: UInt16] = [:]
    nonisolated(unsafe) private static let handle: UnsafeMutableRawPointer? = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    private static let create: CreateFn? = {
        guard let handle, let symbol = dlsym(handle, "IOAVServiceCreateWithService") else { return nil }
        return unsafeBitCast(symbol, to: CreateFn.self)
    }()
    private static let read: I2CFn? = {
        guard let handle, let symbol = dlsym(handle, "IOAVServiceReadI2C") else { return nil }
        return unsafeBitCast(symbol, to: I2CFn.self)
    }()
    private static let write: I2CFn? = {
        guard let handle, let symbol = dlsym(handle, "IOAVServiceWriteI2C") else { return nil }
        return unsafeBitCast(symbol, to: I2CFn.self)
    }()

    struct Volume: Sendable {
        let current: UInt16
        let maximum: UInt16
    }

    func readVolume(displayID: CGDirectDisplayID) -> Volume? {
        guard let reply = readFeature(displayID: displayID) else { return nil }
        lock.lock()
        maximumByDisplay[displayID] = reply.maximum
        lock.unlock()
        return Volume(current: reply.current, maximum: reply.maximum)
    }

    func writeVolume(displayID: CGDirectDisplayID, normalizedValue: Float) -> Bool {
        lock.lock()
        let maximum = maximumByDisplay[displayID]
        lock.unlock()
        guard let maximum, maximum > 0,
              let service = service(for: displayID), let write = Self.write else { return false }
        let value = UInt16((min(1, max(0, normalizedValue)) * Float(maximum)).rounded())
        var packet: [UInt8] = [0x84, 0x03, Self.feature, UInt8(value >> 8), UInt8(value & 0xFF), 0]
        packet[5] = checksum(packet)
        var result: IOReturn = KERN_FAILURE
        for _ in 0..<3 {
            for _ in 0..<2 {
                usleep(10_000)
                result = packet.withUnsafeMutableBytes { bytes in
                    write(service, 0x37, 0x51, bytes.baseAddress!, UInt32(bytes.count))
                }
            }
            if result == KERN_SUCCESS { break }
            usleep(20_000)
        }
        if result != KERN_SUCCESS {
            lock.lock()
            maximumByDisplay.removeValue(forKey: displayID)
            lock.unlock()
        }
        return result == KERN_SUCCESS
    }

    private func readFeature(displayID: CGDirectDisplayID) -> (current: UInt16, maximum: UInt16)? {
        guard CGDisplayIsBuiltin(displayID) == 0,
              let service = service(for: displayID),
              let write = Self.write,
              let read = Self.read
        else { return nil }
        var request: [UInt8] = [0x82, 0x01, Self.feature, 0]
        request[3] = checksum(request, seed: 0x6E)
        for _ in 0..<5 {
            var requestSent = false
            for _ in 0..<2 {
                usleep(10_000)
                let sent = request.withUnsafeMutableBytes {
                    write(service, 0x37, 0x51, $0.baseAddress!, UInt32($0.count))
                }
                if sent == KERN_SUCCESS { requestSent = true }
            }
            guard requestSent else { return nil }
            usleep(50_000)
            var response = [UInt8](repeating: 0, count: 11)
            let received = response.withUnsafeMutableBytes {
                read(service, 0x37, 0, $0.baseAddress!, UInt32($0.count))
            }
            if received == KERN_SUCCESS,
               let reply = DDCVolumeReply.decode(response, feature: Self.feature) {
                return reply
            }
            usleep(20_000)
        }
        return nil
    }

    private func service(for displayID: CGDirectDisplayID) -> ServiceRef? {
        guard let create = Self.create,
              let match = IOServiceMatching("DCPAVServiceProxy") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, match, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        let vendor = CGDisplayVendorNumber(displayID)
        let model = CGDisplayModelNumber(displayID)
        var object = IOIteratorNext(iterator)
        while object != 0 {
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(object, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dictionary = properties?.takeRetainedValue() as? [String: Any] else {
                IOObjectRelease(object)
                object = IOIteratorNext(iterator)
                continue
            }
            let location = (dictionary["Location"] as? String ?? "").lowercased()
            guard !location.contains("embedded"), !location.contains("internal"),
                  let avService = create(kCFAllocatorDefault, object)?.takeRetainedValue(),
                  let edid = readEDID(from: avService) else {
                IOObjectRelease(object)
                object = IOIteratorNext(iterator)
                continue
            }
            let edidVendor = UInt32(edid[8]) << 8 | UInt32(edid[9])
            let edidModel = UInt32(edid[11]) << 8 | UInt32(edid[10])
            guard vendor == edidVendor, model == edidModel else {
                IOObjectRelease(object)
                object = IOIteratorNext(iterator)
                continue
            }
            IOObjectRelease(object)
            return avService
        }
        return nil
    }

    private func readEDID(from service: ServiceRef) -> [UInt8]? {
        guard let read = Self.read else { return nil }
        var bytes = [UInt8](repeating: 0, count: 128)
        let result = bytes.withUnsafeMutableBytes {
            read(service, 0x50, 0, $0.baseAddress!, UInt32($0.count))
        }
        guard result == KERN_SUCCESS,
              bytes.starts(with: [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00]) else { return nil }
        return bytes
    }

    private func checksum(_ bytes: [UInt8], seed: UInt8 = 0x6E ^ 0x51) -> UInt8 {
        var value = seed
        for byte in bytes.dropLast() { value ^= byte }
        return value
    }
}

enum DDCVolumeReply {
    static func decode(_ response: [UInt8], feature: UInt8) -> (current: UInt16, maximum: UInt16)? {
        guard response.count == 11,
              response[2] == 0x02,
              response[3] == 0x00,
              response[4] == feature,
              checksum(response) == response[10] else { return nil }
        let maximum = UInt16(response[6]) << 8 | UInt16(response[7])
        let current = UInt16(response[8]) << 8 | UInt16(response[9])
        guard maximum > 0 else { return nil }
        return (current, maximum)
    }

    static func checksum(_ bytes: [UInt8]) -> UInt8 {
        // IOAVService replies include the source address byte in the packet;
        // MCCS reply checksums start from the DDC host address 0x50.
        var value: UInt8 = 0x50
        for byte in bytes.dropLast() { value ^= byte }
        return value
    }
}
