import SwiftUI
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
    #expect(DDCVolumeRequest.get(0x12) == [0x82, 0x01, 0x12, 0xAE])
    #expect(DDCVolumeRequest.set(0x0123) == [0x84, 0x03, 0x62, 0x01, 0x23, 0xF8])
}

@Test func stereoScalingKeepsBalanceAndHandlesSilence() {
    #expect(ControlValuePolicy.scaledLevels([0.25, 0.5], target: 1) == [0.5, 1])
    #expect(ControlValuePolicy.scaledLevels([1, 0], target: 0.5) == [0.5, 0])
    #expect(ControlValuePolicy.scaledLevels([0, 0], target: 0.25) == [0.25, 0.25])
    #expect(ControlValuePolicy.scaledLevels([0.9], target: 0) == [0])
}

@Test func muteDecisionsRespectNativeStateAndZeroVolume() {
    #expect(MuteAction.decide(volume: 0.4, nativeMute: true) == .native(false))
    #expect(MuteAction.decide(volume: 0.4, nativeMute: false) == .native(true))
    #expect(MuteAction.decide(volume: 0.4, nativeMute: nil) == .silence)
    for state in [true, false, nil] {
        #expect(MuteAction.decide(volume: 0, nativeMute: state) == .restore)
    }
}

@Test func refreshPreservesOnlyPendingOrNewerEdits() {
    let fresh = DisplayControl(id: 1, name: "Display", isBuiltIn: false,
        brightness: 0.8, brightnessMode: .hardware, contrast: 0.7, speakerVolume: 0.6)
    var edit = fresh
    edit.contrast = 0.3
    edit.contrastMessage = "Retry"
    edit.brightness = 0.2
    edit.brightnessMode = .software
    edit.speakerVolume = nil
    edit.speakerWriteFailed = true
    edit.speakerVolumeMessage = "Retry"
    let unchanged = RefreshEdit(pending: false, start: 2, current: 2)
    let pending = RefreshEdit(pending: true, start: 2, current: 2)
    let newer = RefreshEdit(pending: false, start: nil, current: 1)
    let drag = fresh.merging(edit, brightness: pending, contrast: unchanged, speaker: unchanged)
    #expect(drag.brightness == 0.2 && drag.brightnessMode == .software)
    #expect(drag.contrast == 0.7 && drag.contrastMessage == nil)
    #expect(drag.speakerVolume == 0.6 && !drag.speakerWriteFailed)
    let failed = fresh.merging(edit, brightness: unchanged, contrast: newer, speaker: newer)
    #expect(failed.brightness == 0.8 && failed.brightnessMode == .hardware)
    #expect(failed.contrast == 0.3 && failed.contrastMessage == "Retry")
    #expect(failed.speakerVolume == nil && failed.speakerWriteFailed && failed.speakerVolumeMessage == "Retry")
}

@Test func contrastIsHiddenWhenMonitorReportsItUnsupported() {
    var reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x12, 0x00, 0x00, 0x64, 0x00, 0x4B, 0]
    reply[10] = DDCVolumeReply.checksum(reply)
    #expect(DDCVolumeReply.decode(reply, feature: 0x12)?.current == 75)
    reply[3] = 0x01
    reply[10] = DDCVolumeReply.checksum(reply)
    #expect(DDCVolumeReply.decode(reply, feature: 0x12) == nil)
}

@Test func ddcFailuresAreIndependent() {
    var limits = DDCMonitorController.Limits()
    limits[1, .speaker] = 75
    limits[1, .brightness] = 100
    limits[2, .brightness] = 200
    limits[1, .brightness] = nil
    #expect(limits[1, .brightness] == nil && limits[1, .speaker] == 75)
    #expect(limits[2, .brightness] == 200)
    limits[1, .brightness] = 50
    limits[1, .speaker] = nil
    #expect(limits[1, .brightness] == 50)
}

@Test func closeShortcutIgnoresCapsLockOnly() {
    #expect(isMainCloseShortcut("w", flags: .command))
    #expect(isMainCloseShortcut("W", flags: [.command, .capsLock]))
    #expect(!isMainCloseShortcut("w", flags: .capsLock))
    #expect(!isMainCloseShortcut("q", flags: .command))
    for other in [NSEvent.ModifierFlags.shift, .option, .control] {
        #expect(!isMainCloseShortcut("W", flags: [.command, other]))
    }
}

@Test func onlySystemQuitsSkipThePrompt() {
    #expect(!isSystemQuit(nil))
    #expect(!isSystemQuit(0))
    #expect(isSystemQuit(OSType(kAELogOut)))
    #expect(isSystemQuit(OSType(kAEShutDown)))
    #expect(isSystemQuit(OSType(kAERestart)))
}

@MainActor @Test func displayListFitsOnFirstLayout() {
    for height: CGFloat in [120, 222, 360, 590] {
        let host = NSHostingView(rootView: DisplayList {
            Color.clear.frame(width: 300, height: height)
        }.frame(width: 300))
        #expect(host.fittingSize.height == min(height, 360))
    }
}

@Test func undimmedDisplayDoesNotCreateARestorePoint() async {
    // No discovery, so there are no native or DDC targets. Only exercise the 100% fallback.
    let hardware = DisplayHardwareController()
    let id = CGMainDisplayID()
    guard CGDisplayIsOnline(id) != 0 else { return }
    let full = await hardware.setBrightness(1, displayID: id, resetOnly: false)
    #expect(full.mode == .software && full.value == 1)
    #expect(full.message == "Software dimming at 100% leaves the backlight unchanged.")
    let reset = await hardware.setBrightness(1, displayID: id, resetOnly: true)
    #expect(reset.message == "Software dimming is already off.")
}

@Test func singleInstanceLockDetectsContentionAndReleases() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fadernest-lock-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let lockURL = dir.appendingPathComponent("test.lock")

    let first = SingleInstanceLock(url: lockURL)
    #expect(first.result == .acquired)

    let second = SingleInstanceLock(url: lockURL)
    #expect(second.result == .alreadyRunning)

    first.release()
    let third = SingleInstanceLock(url: lockURL)
    #expect(third.result == .acquired)
}

@Test func singleInstanceLockFailsClosedWhenPathInvalid() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("fadernest-notdir-\(UUID().uuidString)")
    try Data("x".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }

    // Parent path is a regular file, so directory creation / open must fail closed.
    let invalid = SingleInstanceLock(url: file.appendingPathComponent("child.lock"))
    if case .failed(let reason) = invalid.result {
        #expect(!reason.isEmpty)
    } else {
        Issue.record("Expected .failed, got \(invalid.result)")
    }
}

@Test func blockedLaunchesTerminateImmediately() {
    #expect(!shouldTerminateImmediately(nil))
    #expect(!shouldTerminateImmediately(.acquired))
    #expect(shouldTerminateImmediately(.alreadyRunning))
    #expect(shouldTerminateImmediately(.failed("permission denied")))
}

@Test func bridgeDestinationPrefersRememberedOrSoleCompatibleOutput() {
    let a = BridgeCandidate(uid: "hdmi-a", name: "Display A")
    let b = BridgeCandidate(uid: "hdmi-b", name: "Display B")
    let empty = BridgeCandidate(uid: "", name: "Unnamed")
    let dup1 = BridgeCandidate(uid: "same", name: "Display 1")
    let dup2 = BridgeCandidate(uid: "same", name: "Display 2")

    #expect(BridgeDestination.resolve(candidates: [], rememberedUID: "hdmi-a") == nil)
    #expect(BridgeDestination.resolve(candidates: [empty], rememberedUID: "") == nil)
    #expect(BridgeDestination.resolve(candidates: [dup1, dup2], rememberedUID: "same") == nil)
    #expect(BridgeDestination.resolve(candidates: [a], rememberedUID: nil) == a)
    #expect(BridgeDestination.resolve(candidates: [a], rememberedUID: "stale") == a)
    #expect(BridgeDestination.resolve(candidates: [a, b], rememberedUID: "hdmi-b") == b)
    #expect(BridgeDestination.resolve(candidates: [a, b], rememberedUID: "stale") == nil)
    #expect(BridgeDestination.resolve(candidates: [a, b], rememberedUID: nil) == nil)
}

@Test func recoveryPolicyPreventsRestartLoopsAndRespectsManualStop() {
    var policy = RecoveryPolicy()
    let first = policy.shouldAutoRecover(interrupted: true, deviceReady: true, micAuthorized: true)
    #expect(first)
    // Second consecutive interruption must not loop.
    let second = policy.shouldAutoRecover(interrupted: true, deviceReady: true, micAuthorized: true)
    #expect(!second)

    // Sustained healthy playback clears the retry limit.
    for _ in 0..<RecoveryPolicy.healthyTicksToReset {
        policy.recordHealthyTick()
    }
    let afterHealthy = policy.shouldAutoRecover(interrupted: true, deviceReady: true, micAuthorized: true)
    #expect(afterHealthy)

    // Explicit stop suppresses recovery until user restarts or leaves virtual device.
    policy.userDidStop()
    let afterManualStop = policy.shouldAutoRecover(interrupted: true, deviceReady: true, micAuthorized: true)
    #expect(!afterManualStop)
    policy.userStarted()
    let afterManualStart = policy.shouldAutoRecover(interrupted: true, deviceReady: true, micAuthorized: true)
    #expect(afterManualStart)
    policy.leftVirtualDevice()
    let afterLeavingVirtual = policy.shouldAutoRecover(interrupted: true, deviceReady: true, micAuthorized: true)
    #expect(afterLeavingVirtual)
}

@Test func recoveryRefreshAndTemporaryPhysicalRouteDoNotResetRetryBudget() {
    var policy = RecoveryPolicy()
    // First interruption consumes the single automatic retry.
    let firstRetry = policy.shouldAutoRecover(interrupted: true, deviceReady: true, micAuthorized: true)
    #expect(firstRetry)

    // Temporary physical routing while recovery is starting must not reset the budget.
    let resetDuringRecovery = policy.observeRoute(isVirtual: false, isBridging: false, isRecovering: true)
    #expect(!resetDuringRecovery)

    // Successful recovery runs refreshAudio() while actively bridging on the virtual device.
    let resetOnVirtualBridge = policy.observeRoute(isVirtual: true, isBridging: true, isRecovering: false)
    #expect(!resetOnVirtualBridge)

    // Immediate second interruption before 10 healthy ticks must be blocked.
    let secondRetry = policy.shouldAutoRecover(interrupted: true, deviceReady: true, micAuthorized: true)
    #expect(!secondRetry)

    // Truly leaving the virtual device after stopping resets cleanly.
    let resetAfterLeaving = policy.observeRoute(isVirtual: false, isBridging: false, isRecovering: false)
    #expect(resetAfterLeaving)
    let retryAfterFreshSession = policy.shouldAutoRecover(interrupted: true, deviceReady: true, micAuthorized: true)
    #expect(retryAfterFreshSession)
}

@Test func unplugFallsBackButLiveMonitorRetryNeverBypassesGain() {
    let fallback = { UInt32(42) }
    #expect(RecoveryPolicy.stopDestination(target: 7, alive: false, interrupted: true, fallback: fallback) == 42)
    #expect(RecoveryPolicy.stopDestination(target: 7, alive: false, interrupted: false, fallback: fallback) == 42)
    #expect(RecoveryPolicy.stopDestination(target: 7, alive: true, interrupted: true, fallback: fallback) == 0)
    #expect(RecoveryPolicy.stopDestination(target: 7, alive: true, interrupted: false, fallback: fallback) == 7)
    #expect(RecoveryPolicy.stopDestination(target: 0, alive: false, interrupted: false, fallback: fallback) == 0)
}

@Test func updateCheckIncludesPublishedPreviewsAndSortsNumerically() throws {
    let json = """
    [{"tag_name":"v0.10.0","prerelease":true,"draft":false},
     {"tag_name":"0.9.0","prerelease":false,"draft":false},
     {"tag_name":"v2.0.0","prerelease":true,"draft":true},
     {"tag_name":"v3.0.0-beta","prerelease":true,"draft":false}]
    """
    let releases = try JSONDecoder().decode([PublishedRelease].self, from: Data(json.utf8))
    let newest = PublishedRelease.newest(in: releases)
    #expect(newest?.version == "0.10.0")
    #expect(newest?.prerelease == true)
    #expect(PublishedRelease.newest(in: []) == nil)
}

@Test func unplugWithoutBuiltInOutputDoesNotChooseAnotherMonitor() {
    #expect(RecoveryPolicy.stopDestination(target: 7, alive: false, interrupted: true, fallback: { 0 }) == 0)
}

@Test func quitAfterInterruptedPlaybackRequiresTheSameDisplay() {
    #expect(RecoveryPolicy.quitDestination(uid: "monitor", candidates: ["other", "monitor"]) == 1)
    #expect(RecoveryPolicy.quitDestination(uid: "monitor", candidates: ["other"]) == nil)
    #expect(RecoveryPolicy.quitDestination(uid: "monitor", candidates: ["monitor", "monitor"]) == nil)
    #expect(RecoveryPolicy.quitDestination(uid: "", candidates: [""]) == nil)
}

@Test func hdmiReconnectRestoresSameDisplayWithSavedAudioAndRespectsSetting() {
    var policy = HDMIReconnectPolicy()
    policy.sessionStarted(uid: "hdmi-1", audio: SavedAudioState(volume: 0.42, muted: true))
    policy.noteDisconnected()

    #expect(policy.waitingForReconnect)
    #expect(policy.savedAudio == SavedAudioState(volume: 0.42, muted: true))

    let disabled = policy.shouldReconnect(
        enabled: false, candidateUIDs: ["hdmi-1"], currentIsBluetooth: false,
        micAuthorized: true, driverInstalled: true
    )
    #expect(!disabled)

    let wrongMonitor = policy.shouldReconnect(
        enabled: true, candidateUIDs: ["hdmi-other"], currentIsBluetooth: false,
        micAuthorized: true, driverInstalled: true
    )
    #expect(!wrongMonitor)

    let duplicateUID = policy.shouldReconnect(
        enabled: true, candidateUIDs: ["hdmi-1", "hdmi-1"], currentIsBluetooth: false,
        micAuthorized: true, driverInstalled: true
    )
    #expect(!duplicateUID)

    let bluetoothSelected = policy.shouldReconnect(
        enabled: true, candidateUIDs: ["hdmi-1"], currentIsBluetooth: true,
        micAuthorized: true, driverInstalled: true
    )
    #expect(!bluetoothSelected)

    let sameMonitor = policy.shouldReconnect(
        enabled: true, candidateUIDs: ["hdmi-1"], currentIsBluetooth: false,
        micAuthorized: true, driverInstalled: true
    )
    #expect(sameMonitor)
}

@Test func hdmiReconnectRespectsManualOverrideAndExternalRouteChanges() {
    var policy = HDMIReconnectPolicy()
    policy.sessionStarted(uid: "hdmi-1", audio: SavedAudioState(volume: 0.6, muted: false))
    policy.noteDisconnected()

    // Unplug fallback to built-in speakers must keep reconnect armed.
    policy.observeExternalRoute(
        isVirtual: false, isBuiltIn: true, isBluetooth: false,
        rememberedAlive: false, isBridging: false, isTransitioning: false
    )
    #expect(policy.waitingForReconnect)
    #expect(!policy.manualOverride)

    // Bluetooth connected while HDMI is absent keeps headphones without permanently blocking later HDMI.
    policy.observeExternalRoute(
        isVirtual: false, isBuiltIn: false, isBluetooth: true,
        rememberedAlive: false, isBridging: false, isTransitioning: false
    )
    #expect(policy.waitingForReconnect)
    #expect(!policy.manualOverride)

    // Switching output while HDMI is still alive is a manual override.
    policy.observeExternalRoute(
        isVirtual: false, isBuiltIn: true, isBluetooth: false,
        rememberedAlive: true, isBridging: false, isTransitioning: false
    )
    #expect(policy.manualOverride)
    #expect(!policy.waitingForReconnect)

    let blocked = policy.shouldReconnect(
        enabled: true, candidateUIDs: ["hdmi-1"], currentIsBluetooth: false,
        micAuthorized: true, driverInstalled: true
    )
    #expect(!blocked)

    // Explicit user restart clears manual override.
    policy.userStarted()
    #expect(!policy.manualOverride)
}

@Test func hdmiReconnectLimitsRetriesAndRestoresAfterWake() {
    var policy = HDMIReconnectPolicy()
    policy.sessionStarted(uid: "hdmi-1", audio: SavedAudioState(volume: 0.35, muted: false))
    policy.noteDisconnected()

    for _ in 0..<HDMIReconnectPolicy.maxAttempts {
        let attempt = policy.shouldReconnect(
            enabled: true, candidateUIDs: ["hdmi-1"], currentIsBluetooth: false,
            micAuthorized: true, driverInstalled: true
        )
        #expect(attempt)
    }
    let exhausted = policy.shouldReconnect(
        enabled: true, candidateUIDs: ["hdmi-1"], currentIsBluetooth: false,
        micAuthorized: true, driverInstalled: true
    )
    #expect(!exhausted)

    // Sustained healthy playback resets retry count.
    for _ in 0..<HDMIReconnectPolicy.healthyTicksToReset {
        policy.recordHealthyTick()
    }
    let afterHealthy = policy.shouldReconnect(
        enabled: true, candidateUIDs: ["hdmi-1"], currentIsBluetooth: false,
        micAuthorized: true, driverInstalled: true
    )
    #expect(afterHealthy)

    // Sleep/wake restores an active session with a fresh retry budget.
    policy.sessionStarted(uid: "hdmi-1", audio: SavedAudioState(volume: 0.35, muted: true))
    policy.noteSleep(activeSession: true)
    let shouldWait = policy.noteWake()
    #expect(shouldWait)
    let wakeReconnect = policy.shouldReconnect(
        enabled: true, candidateUIDs: ["hdmi-1"], currentIsBluetooth: false,
        micAuthorized: true, driverInstalled: true
    )
    #expect(wakeReconnect)

    // Manual override suppresses wake reconnect too.
    policy.noteManualOverride()
    policy.noteSleep(activeSession: true)
    let wakeAfterManual = policy.noteWake()
    #expect(!wakeAfterManual)
}

actor UpdateCheckCalls {
    private(set) var count = 0
    func bump() { count += 1 }
}

@Test func updateCheckComparesPublishedVersions() {
    func release(_ tag: String, prerelease: Bool = false, draft: Bool = false) -> PublishedRelease {
        PublishedRelease(tag_name: tag, prerelease: prerelease, draft: draft)
    }
    #expect(UpdateMonitor.evaluate([], installed: "0.1.0") == .none)
    #expect(UpdateMonitor.evaluate([release("v0.1.0")], installed: "0.1.0") == .current)
    #expect(UpdateMonitor.evaluate([release("v0.10.0", prerelease: true)], installed: "0.1.0")
        == .available(release("v0.10.0", prerelease: true)))
}

@Test @MainActor func automaticUpdateCheckRunsAtMostOnceADay() async {
    let suite = "UpdateMonitorTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let calls = UpdateCheckCalls()
    let monitor = UpdateMonitor(defaults: defaults, installed: "0.1.0") { _ in
        await calls.bump()
        return .current
    }
    let start = Date(timeIntervalSince1970: 1_000_000)
    await monitor.checkIfDue(now: start)
    await monitor.checkIfDue(now: start.addingTimeInterval(3600))
    let afterFirstDay = await calls.count
    #expect(afterFirstDay == 1)
    await monitor.checkIfDue(now: start.addingTimeInterval(UpdateMonitor.day))
    let afterNextDay = await calls.count
    #expect(afterNextDay == 2)
    monitor.automatic = false
    await monitor.checkIfDue(now: start.addingTimeInterval(3 * UpdateMonitor.day))
    let whileDisabled = await calls.count
    #expect(whileDisabled == 2)
}

@Test func displayMemoryKeepsLevelsPerDisplayAndClamps() throws {
    let suite = "DisplayMemoryTests"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let memory = DisplayMemory(defaults: defaults)
    #expect(memory.levels(for: "a") == nil)
    memory.remember(brightness: 0.3, for: "a")
    memory.remember(volume: 2, for: "a")
    memory.remember(brightness: 0.8, for: "b")
    #expect(memory.levels(for: "a") == .init(brightness: 0.3, volume: 1))
    #expect(memory.levels(for: "b") == .init(brightness: 0.8, volume: nil))
    #expect(DisplayMemory(defaults: defaults).levels(for: "b")?.brightness == 0.8)

    // Only a monitor that has worked over DDC is held back while it is not answering.
    #expect(!memory.needsDDC("a", mode: .software))
    memory.rememberDDC(for: "a")
    #expect(memory.needsDDC("a", mode: .software))
    #expect(!memory.needsDDC("a", mode: .hardware))
    #expect(memory.levels(for: "a")?.brightness == 0.3)
    memory.forgetBrightness(for: "a")
    #expect(memory.levels(for: "a") == .init(brightness: nil, volume: 1, ddc: true))
}
