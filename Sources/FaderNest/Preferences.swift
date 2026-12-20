import SwiftUI

struct Preferences: View {
    @ObservedObject var controls: ControlModel
    @State private var status = ""
    @State private var checking = false
    @State private var available = false
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    private let releases = URL(string: "https://github.com/Davin-X/FaderNest/releases")!
    private let guide = URL(string: "https://github.com/Davin-X/FaderNest/blob/main/docs/guide.md")!

    var body: some View {
        Form {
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
                HStack {
                    Button(checking ? "Checking…" : "Check for Updates") {
                        checking = true
                        Task { await check() }
                    }.disabled(checking)
                    Spacer()
                    Link(available ? "Download update ↗" : "GitHub releases ↗", destination: releases)
                }
                if !status.isEmpty { Text(status).font(.callout).foregroundStyle(.secondary) }
            }
            Section("Help") {
                Link("Setup, permissions & recovery guide ↗", destination: guide)
            }
        }
        .background(SettingsPlacement())
        .formStyle(.grouped).frame(width: 450, height: 580)
    }

    private func check() async {
        defer { checking = false }
        available = false
        do {
            let url = URL(string: "https://api.github.com/repos/Davin-X/FaderNest/releases?per_page=100")!
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
            switch (response as? HTTPURLResponse)?.statusCode {
            case 404: status = "No published release found."
            case 200:
                let releases = try JSONDecoder().decode([PublishedRelease].self, from: data)
                guard let latest = PublishedRelease.newest(in: releases) else {
                    status = "No published version found."
                    return
                }
                available = latest.version.compare(version, options: .numeric) == .orderedDescending
                let kind = latest.prerelease ? "Pre-release" : "Version"
                status = available ? "\(kind) \(latest.version) is available." : "You’re up to date."
            default: status = "GitHub couldn’t check for updates. Try again later."
            }
        } catch { status = "Couldn’t reach GitHub. Check your connection." }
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
