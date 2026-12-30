import AppKit
import SwiftUI

struct ControlPanel: View {
    @ObservedObject var controls: ControlModel
    let updates: UpdateMonitor
    @State private var expandedDisplays: Set<CGDirectDisplayID> = []
    var inMenu = false
    @Environment(\.openWindow) private var openWindow

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let release = updates.available {
                Link("Update available: \(release.version) ↗", destination: UpdateMonitor.releasesPage)
                    .font(.caption.weight(.semibold))
            }
            audioSection
            DisplayList { brightnessSection }
            keyboardFooter
        }
        .padding(16)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @State private var hint: String?

    private var header: some View {
        HStack(spacing: 11) {
            Image(nsImage: Bundle.main.image(forResource: "FaderNest") ?? NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 46, height: 46)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("FaderNest").font(.system(size: 16, weight: .semibold, design: .rounded))
                Text(hint ?? "\(controls.displays.count) connected \(controls.displays.count == 1 ? "display" : "displays")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                SettingsPlacement.request(inMenu: inMenu)
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .frame(width: 30, height: 30)
                    .background(.quaternary, in: Circle())
            }
                .buttonStyle(.plain).help("Settings and updates")
                .onHover { hint = $0 ? "Settings and updates" : nil }.accessibilityLabel("Settings")
            Button(action: controls.refresh) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(.quaternary, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Refresh displays and audio")
            .onHover { hint = $0 ? "Refresh displays and audio" : nil }
            .accessibilityLabel("Refresh displays and audio")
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
            HStack(spacing: 6) {
                if controls.outputDevices.count > 1 && !controls.starting && !controls.stopping {
                    Menu {
                        ForEach(controls.outputDevices) { device in
                            Button {
                                controls.selectOutputDevice(device)
                            } label: {
                                if device.id == controls.activeOutputID {
                                    Label(device.name, systemImage: "checkmark")
                                } else {
                                    Text(device.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "hifispeaker.fill").foregroundStyle(.teal)
                            Text(controls.bridging ? controls.destination : controls.outputName)
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .font(.headline)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Audio output device")
                } else {
                    Label {
                        Text(controls.bridging ? controls.destination : controls.outputName)
                    } icon: {
                        Image(systemName: "hifispeaker.fill").foregroundStyle(.teal)
                    }
                    .font(.headline).lineLimit(1)
                }
                Spacer(minLength: 4)
                if controls.bridging {
                    Menu {
                        Button("Stop HDMI volume…", role: .destructive) { controls.toggleBridge() }
                    } label: {
                        HStack(spacing: 3) {
                            Label("Software volume", systemImage: "checkmark.circle.fill")
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.teal)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Software volume options")
                    .accessibilityLabel("Software volume, running. Open options to stop.")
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
                    FaderSlider(value: Binding(get: { controls.outputVolume },
                                               set: { controls.setOutputVolume($0) }),
                                tint: .teal,
                                knobSize: 18)
                        .accessibilityLabel("Output volume")
                    Text(controls.nativeMute == true ? "Muted" : "\(ControlValuePolicy.percentage(controls.outputVolume))%")
                        .monospacedDigit().frame(width: 52, alignment: .trailing)
                }
            }
            if !controls.bridging && controls.compatible && !controls.stopping && !controls.canControlOutput {
                Button(controls.starting ? "Starting…" : "Enable HDMI volume") { controls.toggleBridge() }
                    .buttonStyle(.borderedProminent)
                    .disabled(controls.starting)
            } else if !controls.bridging && !controls.stopping && !controls.starting && controls.availableDestinations.count > 1 {
                Menu("Choose display…") {
                    ForEach(controls.availableDestinations) { output in
                        Button(output.name) { controls.selectBridgeDestination(output) }
                    }
                }
                .controlSize(.small)
                .fixedSize()
            }
            if controls.stopping {
                Text("Restoring audio output…").font(.caption)
            } else if controls.starting {
                Text("Allow microphone access for the virtual audio input if prompted.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let message = controls.audioMessage {
                VStack(alignment: .leading, spacing: 6) {
                    if !controls.bridging && !controls.canControlOutput && !controls.routeStatus.isEmpty {
                        let micLabel = switch controls.micStatus {
                        case .authorized: "Allowed"
                        case .denied, .restricted: "Denied"
                        default: "Not asked"
                        }
                        Text("Route: \(controls.routeStatus) · Driver: \(controls.driverInstalled ? "Installed" : "Missing") · Mic: \(micLabel)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.72))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(message)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        if controls.micStatus == .denied || controls.micStatus == .restricted {
                            Button("Mic Settings") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .font(.system(size: 11, weight: .medium))
                            .buttonStyle(.plain)
                            .foregroundStyle(.teal)
                        }
                        Button("Sound Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!)
                        }
                        .font(.system(size: 11, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(.teal)
                    }
                }
            }
        }
        .padding(13)
        .background(.quaternary.opacity(0.36), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
        }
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
            if inMenu || (controls.mirrorKeys && !controls.isKeyMirroringEnabled) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if controls.mirrorKeys && !controls.isKeyMirroringEnabled {
                        Text(controls.keyMessage).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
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
                        .font(.caption.weight(.medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(.teal)
                    }
                }
            }
        }
    }

    private func emptyState(_ title: String, detail: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(.secondary).frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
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
                    .foregroundStyle(.orange)
                Text(display.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if display.brightnessMode != .hardware {
                    Text(display.brightnessMode == .software ? "Software dimming" : "Unavailable")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if display.brightnessMessage != nil || display.speakerVolumeMessage != nil {
                    Button { showDetails.toggle() } label: {
                        Image(systemName: "info.circle")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(showDetails ? "Hide control details" : "Show control details")
                    .accessibilityLabel("\(display.name) control details")
                }
            }
            HStack(spacing: 7) {
                Image(systemName: "sun.max")
                    .font(.system(size: 10))
                    .foregroundStyle(.primary.opacity(0.65))
                    .frame(width: 16)
                FaderSlider(value: brightnessBinding, tint: .orange, knobSize: 15, step: controls.step)
                    .accessibilityLabel("\(display.name) brightness")
                    .disabled(!display.brightnessSupported)
                Text(display.brightnessSupported ? "\(ControlValuePolicy.percentage(display.brightness))%" : "N/A")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(display.brightnessSupported ? AnyShapeStyle(.primary.opacity(0.75)) : AnyShapeStyle(.secondary))
                    .frame(width: 34, alignment: .trailing)
            }
            if showDetails || !display.brightnessSupported, let message = display.brightnessMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(display.brightnessMode == .software ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let contrast = display.contrast {
                HStack(spacing: 7) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 10))
                        .foregroundStyle(.primary.opacity(0.65))
                        .frame(width: 16)
                    FaderSlider(value: contrastBinding, tint: .gray, knobSize: 15)
                        .accessibilityLabel("\(display.name) contrast")
                    Text("\(ControlValuePolicy.percentage(contrast))%")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.75))
                        .frame(width: 34, alignment: .trailing)
                }
                .help("Contrast")
            }
            if let message = display.contrastMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let volume = display.speakerVolume {
                HStack(spacing: 7) {
                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 10))
                        .foregroundStyle(.primary.opacity(0.65))
                        .frame(width: 16)
                    FaderSlider(value: speakerBinding, tint: .teal, knobSize: 15)
                        .accessibilityLabel("\(display.name) speaker volume")
                    Text("\(ControlValuePolicy.percentage(volume))%")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.75))
                        .frame(width: 34, alignment: .trailing)
                }
            }
            if showDetails || display.speakerWriteFailed, let message = display.speakerVolumeMessage {
                HStack(spacing: 7) {
                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if showDetails && !display.isBuiltIn && (display.brightnessMode != .hardware || display.speakerVolume == nil) {
                HStack {
                    Spacer()
                    Button("Retry DDC") { controls.refresh() }
                        .controlSize(.mini)
                }
            }
        }
        .padding(11)
        .background(.quaternary.opacity(0.36), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
        }
    }

    private var brightnessBinding: Binding<Double> {
        Binding(
            get: { controls.displays.first(where: { $0.id == display.id })?.brightness ?? display.brightness },
            set: { controls.setBrightness($0, for: display.id) }
        )
    }

    private var contrastBinding: Binding<Double> {
        Binding(
            get: { controls.displays.first(where: { $0.id == display.id })?.contrast ?? display.contrast ?? 0 },
            set: { controls.setContrast($0, for: display.id) }
        )
    }

    private var speakerBinding: Binding<Double> {
        Binding(
            get: { controls.displays.first(where: { $0.id == display.id })?.speakerVolume ?? display.speakerVolume ?? 0 },
            set: { controls.setSpeakerVolume($0, for: display.id) }
        )
    }

}

private struct FaderSlider: View {
    @Binding var value: Double
    let tint: Color
    var knobSize: CGFloat = 16
    var step: Double = 0.05
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width - knobSize, 1)
            let clamped = ControlValuePolicy.clamp(value)
            let fillWidth = width * clamped + knobSize / 2
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.15))
                    .frame(height: 5)
                Capsule()
                    .fill(tint)
                    .frame(width: max(fillWidth, 5), height: 5)
                Circle()
                    .fill(.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
                    .overlay(Circle().strokeBorder(.black.opacity(0.08), lineWidth: 0.5))
                    .offset(x: width * clamped)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard isEnabled else { return }
                        value = ControlValuePolicy.clamp((drag.location.x - knobSize / 2) / width)
                    }
            )
        }
        .frame(height: max(knobSize, 28))
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(ControlValuePolicy.percentage(ControlValuePolicy.clamp(value)))%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjust(step)
            case .decrement: adjust(-step)
            @unknown default: break
            }
        }
    }

    private func adjust(_ delta: Double) {
        guard isEnabled else { return }
        value = ControlValuePolicy.clamp(value + delta)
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
