import AppKit
import Darwin
import SwiftUI

@main
struct FaderNestApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("FaderNest", id: "main") {
            ControlPanel(controls: delegate.controls)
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

        Settings { Preferences(controls: delegate.controls) }

        MenuBarExtra {
            ControlPanel(controls: delegate.controls, inMenu: true)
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
    private var isDuplicate: Bool
    private var quitting = false
    private var askingExit = false
    private var poweringOff = false
    weak var mainWindow: NSWindow? {
        didSet {
            mainWindow?.standardWindowButton(.closeButton)?.target = self
            mainWindow?.standardWindowButton(.closeButton)?.action = #selector(requestExit)
        }
    }

    private var closeMonitor: Any?
    @objc func requestExit() { controls.requestExit() }
    @objc private func handlePowerOff() { poweringOff = true }

    override init() {
        let duplicate = !instanceLock.acquired
        isDuplicate = duplicate
        controls = ControlModel(startImmediately: !duplicate)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if isDuplicate {
            let other = NSRunningApplication
                .runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.fadernest.app")
                .first { $0 != .current }
            other?.activate(options: .activateAllWindows)
            let alert = NSAlert()
            alert.messageText = "FaderNest is already running"
            if let path = other?.bundleURL?.path {
                alert.informativeText = "Another copy is already open at \(path). Quit it first to avoid audio or brightness conflicts."
            } else {
                alert.informativeText = "Another copy of FaderNest is already open. Quit it first to avoid audio or brightness conflicts."
            }
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handlePowerOff),
            name: NSWorkspace.willPowerOffNotification,
            object: nil
        )
        closeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let mainWindow = self.mainWindow, event.window === mainWindow,
                  isMainCloseShortcut(event.charactersIgnoringModifiers, flags: event.modifierFlags) else { return event }
            self.requestExit()
            return nil
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard !isDuplicate else { return }
        controls.checkKeyAccess()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isDuplicate { return .terminateNow }
        guard !quitting else { return .terminateLater }
        if !poweringOff {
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

private final class SingleInstanceLock {
    private var fd: Int32 = -1
    let acquired: Bool

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        try? FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        let lockPath = caches.appendingPathComponent("com.fadernest.app.lock").path
        let descriptor = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else {
            // Do not block launch if the lock directory is unwritable.
            acquired = true
            return
        }
        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            fd = descriptor
            acquired = true
        } else {
            close(descriptor)
            acquired = false
        }
    }

    deinit {
        if fd >= 0 { close(fd) }
    }
}
