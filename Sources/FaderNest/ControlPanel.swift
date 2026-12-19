import AppKit
import SwiftUI

struct ControlPanel: View {
    @ObservedObject var controls: ControlModel
    @State private var expandedDisplays: Set<CGDirectDisplayID> = []
    var inMenu = false
    @Environment(\.openWindow) private var openWindow

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            audioSection
            DisplayList { brightnessSection }
            keyboardFooter
        }
        .padding(16)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 46, height: 46)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("FaderNest").font(.system(size: 16, weight: .semibold, design: .rounded))
                Text("\(controls.displays.count) connected displays")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                SettingsPlacement.request(inMenu: inMenu)
                openSettings()
            } label: {
                Image(systemName: "gearshape").frame(width: 30, height: 30)
            }
                .buttonStyle(.plain).help("Settings and updates").accessibilityLabel("Settings")
            Button(action: controls.refresh) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(.quaternary, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Refresh displays and audio")
        }
    }

    private var brightnessSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Displays").font(.headline)
                Spacer()
                Toggle("Link brightness", isOn: $controls.linksBrightness)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                    .help("Adjust every supported display together")
                Text("Link brightness").accessibilityHidden(true).font(.caption).foregroundStyle(.secondary)
            }

            if controls.displays.isEmpty {
                emptyState("No displays detected", detail: "Connect a display, then refresh.", icon: "display")
            } else {
                ForEach(controls.displays) { display in
                    DisplayCard(showDetails: Binding(
                        get: { expandedDisplays.contains(display.id) },
                        set: { expanded in
                            if expanded { expandedDisplays.insert(display.id) }
                            else { expandedDisplays.remove(display.id) }
                        }
                    ), display: display, controls: controls)
                }
            }
        }
    }

    private var audioSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(controls.bridging ? controls.destination : controls.outputName,
                      systemImage: "hifispeaker.fill")
                    .font(.headline).lineLimit(1)
                Spacer()
                if controls.bridging {
                    Menu {
                        Button("Stop HDMI volume") { controls.toggleBridge() }
                    } label: {
                        Label("Software volume", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            if controls.canControlOutput {
                HStack(spacing: 10) {
                    Button(action: controls.toggleMute) {
                        Image(systemName: controls.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(controls.muted ? "Unmute" : "Mute")
                    Slider(value: Binding(get: { controls.outputVolume },
                                          set: { controls.setOutputVolume($0) }), in: 0...1)
                        .tint(.teal)
                        .accessibilityLabel("Output volume")
                    Text(controls.nativeMute == true ? "Muted" : "\(ControlValuePolicy.percentage(controls.outputVolume))%")
                        .monospacedDigit().frame(width: 52, alignment: .trailing)
                }
            }
            if !controls.bridging && controls.compatible && !controls.stopping && !controls.canControlOutput {
                Button(controls.starting ? "Starting…" : "Enable HDMI volume") { controls.toggleBridge() }
                    .buttonStyle(.borderedProminent)
                    .disabled(controls.starting)
            }
            if controls.stopping {
                Text("Restoring audio output…").font(.caption)
            } else if controls.starting {
                Text("Allow microphone access for the virtual audio input if prompted.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let message = controls.audioMessage {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(message)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Sound Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!)
                    }
                    .font(.system(size: 10, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
            }
        }
        .padding(13)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
    }

    private var keyboardFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle().fill(.separator).frame(height: 1)
            HStack {
                Label(controls.isKeyMirroringEnabled ? "Brightness keys on" : (controls.mirrorKeys ? "Brightness keys" : "Brightness keys off"),
                      systemImage: "keyboard")
                    .font(.caption).foregroundStyle(.secondary)
                if controls.mirrorKeys && !controls.isKeyMirroringEnabled {
                    Button("Accessibility…") { controls.enableBrightnessKeyMirroring() }.controlSize(.small)
                }
                Spacer()
                Button("Quit…") { controls.requestExit() }
                    .controlSize(.small)
            }
            if inMenu {
                Button("Show in Dock") {
                    NSApp.setActivationPolicy(.regular)
                    if let window = NSApp.windows.first(where: { $0.title == "FaderNest" && $0.canBecomeMain }) {
                        window.makeKeyAndOrderFront(nil)
                    } else {
                        openWindow(id: "main")
                    }
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.borderless)
            }
            if controls.mirrorKeys && !controls.isKeyMirroringEnabled {
                Text(controls.keyMessage).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func emptyState(_ title: String, detail: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(.tertiary).frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(13)
        .background(.quaternary.opacity(0.42), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct DisplayCard: View {
    @Binding var showDetails: Bool
    let display: DisplayControl
    @ObservedObject var controls: ControlModel

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                Text(display.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if display.brightnessMode != .hardware {
                    Text(display.brightnessMode == .software ? "Software dimming" : "Unavailable")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if display.brightnessMessage != nil || display.speakerVolumeMessage != nil {
                    Button { showDetails.toggle() } label: { Image(systemName: "info.circle") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(display.name) control details")
                }
            }
            HStack(spacing: 7) {
                Image(systemName: "sun.max")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Slider(value: brightnessBinding, in: 0...1)
                    .controlSize(.small)
                    .tint(.orange)
                    .accessibilityLabel("\(display.name) brightness")
                    .disabled(!display.brightnessSupported)
                Text(display.brightnessSupported ? "\(ControlValuePolicy.percentage(display.brightness))%" : "N/A")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(display.brightnessSupported ? .secondary : .tertiary)
                    .frame(width: 34, alignment: .trailing)
            }
            if showDetails || !display.brightnessSupported, let message = display.brightnessMessage {
                Text(message)
                    .font(.system(size: 9))
                    .foregroundStyle(display.brightnessMode == .software ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let volume = display.speakerVolume {
                HStack(spacing: 7) {
                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Slider(value: speakerBinding, in: 0...1)
                        .controlSize(.small)
                        .tint(.teal)
                        .accessibilityLabel("\(display.name) speaker volume")
                    Text("\(ControlValuePolicy.percentage(volume))%")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
            } else if showDetails || display.speakerWriteFailed, let message = display.speakerVolumeMessage {
                HStack(spacing: 7) {
                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text(message)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(11)
        .background(.quaternary.opacity(0.36), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 1)
        }
    }

    private var brightnessBinding: Binding<Double> {
        Binding(
            get: { controls.displays.first(where: { $0.id == display.id })?.brightness ?? display.brightness },
            set: { controls.setBrightness($0, for: display.id) }
        )
    }

    private var speakerBinding: Binding<Double> {
        Binding(
            get: { controls.displays.first(where: { $0.id == display.id })?.speakerVolume ?? display.speakerVolume ?? 0 },
            set: { controls.setSpeakerVolume($0, for: display.id) }
        )
    }

}

struct DisplayList<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content().fixedSize(horizontal: false, vertical: true)
            ScrollView { content() }.frame(height: 360)
        }
        .frame(maxHeight: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}
