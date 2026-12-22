import AppKit
import Darwin
import SwiftUI

@main
struct FaderNestApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("FaderNest", id: "main") {
            ControlPanel(controls: delegate.controls, updates: delegate.updates)
                .frame(width: 390)
                .background(WindowHook(delegate: delegate))
        }
        .windowResizability(.contentSize)

        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit FaderNest…") { delegate.requestExit() }.keyboardShortcut("q")
            }
            CommandMenu("Controls") {
                Button("Reset Software Dimming") { delegate.controls.resetDimming() }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                Button("Increase External Brightness") { delegate.controls.adjustExternal(1) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Button("Decrease External Brightness") { delegate.controls.adjustExternal(-1) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                Button("Refresh Devices") { delegate.controls.refresh() }.keyboardShortcut("r")
            }
        }

        Settings { Preferences(controls: delegate.controls, updates: delegate.updates) }

        MenuBarExtra {
            ControlPanel(controls: delegate.controls, updates: delegate.updates, inMenu: true)
                .frame(width: 390)
                .environment(\.controlActiveState, .key)
                .onAppear { delegate.controls.checkKeyAccess() }
        } label: {
            Image(nsImage: MenuIcon.image).accessibilityLabel("FaderNest")
        }
        .menuBarExtraStyle(.window)
    }
}

private struct WindowHook: NSViewRepresentable {
    let delegate: AppDelegate
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { delegate.mainWindow = view.window }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let instanceLock = SingleInstanceLock()
    let controls: ControlModel
    let updates = UpdateMonitor()
    private var blockedLaunch: SingleInstanceLock.Result?
    private var quitting = false
    private var askingExit = false
    weak var mainWindow: NSWindow? {
        didSet {
            mainWindow?.standardWindowButton(.closeButton)?.target = self
            mainWindow?.standardWindowButton(.closeButton)?.action = #selector(requestExit)
        }
    }

    private var closeMonitor: Any?
    @objc func requestExit() { controls.requestExit() }

    override init() {
        let result = instanceLock.result
        blockedLaunch = result == .acquired ? nil : result
        controls = ControlModel(startImmediately: result == .acquired)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let blockedLaunch {
            let alert = NSAlert()
            let other: NSRunningApplication?
            switch blockedLaunch {
            case .alreadyRunning:
                other = NSRunningApplication
                    .runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.fadernest.app")
                    .first { $0 != .current }
                alert.messageText = "FaderNest is already running"
                if let path = other?.bundleURL?.path {
                    alert.informativeText = "Another copy is already open at \(path). Quit it first to avoid audio or brightness conflicts."
                } else {
                    alert.informativeText = "Another copy of FaderNest is already open. Quit it first to avoid audio or brightness conflicts."
                }
            case .failed(let reason):
                other = nil
                alert.messageText = "Could not start FaderNest safely"
                alert.informativeText = "FaderNest could not acquire its single-instance lock (\(reason)). Close other copies and check permissions for ~/Library/Caches."
            case .acquired:
                return
            }
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            // Reactivate the original copy after dismissing the alert so focus returns cleanly.
            other?.activate(options: .activateAllWindows)
            NSApp.terminate(nil)
            return
        }
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        updates.start()
        closeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let mainWindow = self.mainWindow, event.window === mainWindow,
                  isMainCloseShortcut(event.charactersIgnoringModifiers, flags: event.modifierFlags) else { return event }
            self.requestExit()
            return nil
        }
        NSApp.setActivationPolicy(.regular)
        if atLogin {
            // Stay in the menu bar. Queued after WindowHook has set mainWindow.
            DispatchQueue.main.async { [weak self] in self?.mainWindow?.close() }
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard blockedLaunch == nil else { return }
        controls.checkKeyAccess()
        controls.refreshPermissions()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard blockedLaunch == nil else { return false }
        let window = mainWindow ?? NSApp.windows.first { $0.title == "FaderNest" && $0.canBecomeMain }
        guard let window else { return true }
        // "Keep in Menu Bar" switches to .accessory; reopen from Finder or the Dock must restore the window.
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if shouldTerminateImmediately(blockedLaunch) { return .terminateNow }
        guard !quitting else { return .terminateLater }
        // Read from each quit request, so a cancelled logout cannot silence later quits.
        let reason = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.enumCodeValue
        if !isSystemQuit(reason) {
            guard !askingExit else { return .terminateCancel }
            askingExit = true
            let shouldQuit = controls.promptExit()
            askingExit = false
            if !shouldQuit { return .terminateCancel }
        }
        quitting = true
        Task {
            await controls.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

extension ControlModel {
    func requestExit() {
        NSApp.terminate(nil)
    }

    fileprivate func promptExit() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Keep FaderNest running?"
        alert.informativeText = "Keep your controls and HDMI audio active in the menu bar, or quit and restore the original output. Direct playback may be louder."
        alert.addButton(withTitle: "Keep in Menu Bar")
        alert.addButton(withTitle: "Quit Completely")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSApp.windows.filter { $0.canBecomeMain }.forEach { $0.orderOut(nil) }
            NSApp.setActivationPolicy(.accessory)
            return false
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }
}

func isMainCloseShortcut(_ key: String?, flags: NSEvent.ModifierFlags) -> Bool {
    flags.intersection([.command, .option, .control, .shift]) == .command && key?.lowercased() == "w"
}

func isSystemQuit(_ reason: OSType?) -> Bool {
    guard let reason else { return false }
    return [kAELogOut, kAEReallyLogOut, kAERestart, kAEShutDown, kAEShowRestartDialog, kAEShowShutdownDialog]
        .contains { OSType($0) == reason }
}

func shouldTerminateImmediately(_ blockedLaunch: SingleInstanceLock.Result?) -> Bool {
    guard let blockedLaunch else { return false }
    return blockedLaunch != .acquired
}

final class SingleInstanceLock {
    enum Result: Equatable {
        case acquired
        case alreadyRunning
        case failed(String)
    }

    private var fd: Int32 = -1
    let result: Result

    static var defaultURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return caches.appendingPathComponent("com.fadernest.app.lock")
    }

    init(url: URL = SingleInstanceLock.defaultURL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            result = .failed(error.localizedDescription)
            return
        }
        let descriptor = open(url.path, O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else {
            result = .failed(String(cString: strerror(errno)))
            return
        }
        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            fd = descriptor
            result = .acquired
        } else {
            let code = errno
            close(descriptor)
            result = (code == EWOULDBLOCK || code == EAGAIN) ? .alreadyRunning : .failed(String(cString: strerror(code)))
        }
    }

    func release() {
        guard fd >= 0 else { return }
        close(fd)
        fd = -1
    }

    deinit { release() }
}
