import ServiceManagement
import SwiftUI

struct Preferences: View {
    @ObservedObject var controls: ControlModel
    @Bindable var updates: UpdateMonitor
    @State private var status = ""
    @State private var checking = false
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    private let releases = URL(string: "https://github.com/Davin-X/FaderNest/releases")!
    private let guide = URL(string: "https://github.com/Davin-X/FaderNest/blob/main/docs/guide.md")!

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open FaderNest at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, on in
                        // Writing the real state back below re-enters this handler; do nothing then.
                        guard on != (SMAppService.mainApp.status == .enabled) else { return }
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { status = "Could not change the login item: \(error.localizedDescription)" }
                        if SMAppService.mainApp.status == .requiresApproval {
                            status = "Allow FaderNest in System Settings → General → Login Items."
                        }
                        opensAtLogin = SMAppService.mainApp.status == .enabled
                    }
            }
            Section("Displays") {
                Toggle("Link display brightness", isOn: $controls.linksBrightness)
                Toggle("Mirror brightness keys to external displays", isOn: $controls.mirrorKeys)
                if controls.mirrorKeys && !controls.isKeyMirroringEnabled {
                    Button("Open Accessibility Settings…") { controls.enableBrightnessKeyMirroring() }
                }
                Picker("Brightness step", selection: $controls.step) {
                    ForEach([1, 2, 5, 10], id: \.self) { n in
                        Text("\(n)%").tag(Double(n) / 100)
                    }
                }
                Toggle(isOn: $controls.restoreDisplayLevels) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Remember each monitor's levels")
                        Text("Restore brightness and monitor volume when a display reconnects.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("Audio") {
                Toggle(isOn: $controls.autoReconnectHDMI) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Automatically reconnect HDMI audio")
                        Text("Restore software volume when your previous display reconnects.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("Keyboard") {
                LabeledContent("External brightness in FaderNest", value: "⌥⌘↑ / ⌥⌘↓")
                LabeledContent("Refresh devices", value: "⌘R")
                LabeledContent("Reset software dimming", value: "⌥⌘0")
                LabeledContent("Mute and volume", value: "F10 / F11 / F12")
            }
            Section("FaderNest \(version)") {
                Toggle("Check for updates automatically", isOn: $updates.automatic)
                HStack {
                    Button(checking ? "Checking…" : "Check for Updates") {
                        checking = true
                        Task {
                            let result = await updates.check()
                            checking = false
                            show(result)
                        }
                    }.disabled(checking)
                    Spacer()
                    Link(updates.available == nil ? "GitHub releases ↗" : "Download update ↗", destination: releases)
                }
                if let message {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("Help") {
                Link("Setup, permissions & recovery guide ↗", destination: guide)
            }
        }
        .background(SettingsPlacement())
        .formStyle(.grouped).frame(width: 450, height: 580)
    }

    private var message: String? {
        if !status.isEmpty { return status }
        guard let release = updates.available else { return nil }
        return "\(release.prerelease ? "Pre-release" : "Version") \(release.version) is available."
    }

    private func show(_ result: UpdateCheck) {
        status = switch result {
        case .current: "You’re up to date."
        case .available(let release): "\(release.prerelease ? "Pre-release" : "Version") \(release.version) is available."
        case .none: "No published release found."
        case .failed: "Couldn’t check for updates. Check your connection and try again."
        }
    }
}

/// Capture the originating screen before SwiftUI activates its separate Settings window.
struct SettingsPlacement: NSViewRepresentable {
    private static weak var settingsWindow: NSWindow?
    private static var target: NSScreen?

    static func request(inMenu: Bool) {
        let pointer = NSEvent.mouseLocation
        let source = inMenu ? NSApp.keyWindow : NSApp.windows.first { $0.title == "FaderNest" && $0.canBecomeMain }
        target = source?.screen ?? NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        DispatchQueue.main.async { positionIfNeeded() }
    }

    private static func positionIfNeeded() {
        guard let window = settingsWindow, let screen = target else { return }
        target = nil
        let visible = screen.visibleFrame
        var frame = window.frame
        frame.origin = NSPoint(x: (visible.midX - frame.width / 2).rounded(),
                               y: (visible.midY - frame.height / 2).rounded())
        window.setFrame(window.constrainFrameRect(frame, to: screen), display: true)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            SettingsPlacement.settingsWindow = window
            DispatchQueue.main.async { SettingsPlacement.positionIfNeeded() }
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}
}
