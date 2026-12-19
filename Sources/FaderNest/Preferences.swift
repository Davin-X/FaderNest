import SwiftUI

struct Preferences: View {
    @ObservedObject var controls: ControlModel
    @State private var status = ""
    @State private var checking = false
    @State private var available = false
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    private let releases = URL(string: "https://github.com/Davin-X/FaderNest/releases")!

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
            Section("Keyboard") {
                LabeledContent("External brightness in FaderNest", value: "⌥⌘↑ / ⌥⌘↓")
                LabeledContent("Refresh devices", value: "⌘R")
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
        }
        .formStyle(.grouped).frame(width: 450, height: 465)
    }

    private func check() async {
        struct Release: Decodable { let tag_name: String }
        defer { checking = false }
        available = false
        do {
            let url = URL(string: "https://api.github.com/repos/Davin-X/FaderNest/releases/latest")!
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
            switch (response as? HTTPURLResponse)?.statusCode {
            case 404: status = "No published release found."
            case 200:
                let tag = try JSONDecoder().decode(Release.self, from: data).tag_name
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                available = latest.compare(version, options: .numeric) == .orderedDescending
                status = available ? "Version \(latest) is available." : "You’re up to date."
            default: status = "GitHub couldn’t check for updates. Try again later."
            }
        } catch { status = "Couldn’t reach GitHub. Check your connection." }
    }
}
