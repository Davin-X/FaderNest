import Testing
@testable import FaderNest

@Test func ddcVolumeReplyDecodesOnlyValidVolumeResponse() throws {
    var packet: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x62, 0x00, 0x00, 0x64, 0x00, 0x32, 0]
    packet[10] = DDCVolumeReply.checksum(packet)
    #expect(packet[10] == 0x80)

    let decoded = try #require(DDCVolumeReply.decode(packet, feature: 0x62))
    #expect(decoded.maximum == 100)
    #expect(decoded.current == 50)

    var badChecksum = packet
    badChecksum[10] ^= 0x01
    #expect(DDCVolumeReply.decode(badChecksum, feature: 0x62) == nil)

    for index in [2, 3, 4] {
        var invalid = packet
        invalid[index] ^= 0x01
        invalid[10] = DDCVolumeReply.checksum(invalid)
        #expect(DDCVolumeReply.decode(invalid, feature: 0x62) == nil)
    }
}

@Test func volumePolicyClampsAndRemembersMuteLevel() {
    #expect(ControlValuePolicy.clamp(-1) == 0)
    #expect(ControlValuePolicy.clamp(2) == 1)
    #expect(ControlValuePolicy.percentage(0.999) == 100)

    var memory = MuteMemory()
    memory.remember(0.73)
    memory.remember(0)
    #expect(abs(memory.restoreVolume - 0.73) < 0.0001)
}

@Test func newerDebouncedWriteInvalidatesOlderRevision() {
    var gate = DebounceRevision()
    let older = gate.issue()
    let newer = gate.issue()
    #expect(!gate.accepts(older))
    #expect(gate.accepts(newer))
}

@Test func hardwareReadRecoveryClearsSoftwareFallback() {
    var state = BrightnessFallbackState()
    state.recordSoftwareLevel(0.42, for: 7)
    #expect(state.level(for: 7) == 0.42)
    #expect(state.hasSoftwareLevels)

    let recovered = state.recoverHardware(for: 7)
    #expect(recovered)
    #expect(state.level(for: 7) == nil)
    #expect(!state.hasSoftwareLevels)
    let recoveredAgain = state.recoverHardware(for: 7)
    #expect(!recoveredAgain)
}

@Test func speakerVolumeRequestsIncludeBothAddresses() {
    #expect(DDCVolumeRequest.get(0x62) == [0x82, 0x01, 0x62, 0xDE])
    #expect(DDCVolumeRequest.get(0x10) == [0x82, 0x01, 0x10, 0xAC])
    #expect(DDCVolumeRequest.set(0x0123) == [0x84, 0x03, 0x62, 0x01, 0x23, 0xF8])
}
