import AppKit

final class MediaKeyMonitor {
    private var eventMonitor: Any?

    var isActive: Bool { eventMonitor != nil }

    func start(handler: @escaping (Double) -> Void) {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { event in
            guard event.subtype.rawValue == 8 else { return }
            let data = event.data1
            let keyCode = (data >> 16) & 0xFFFF
            let keyState = (data >> 8) & 0xFF
            guard keyState == 0x0A else { return }
            switch keyCode {
            case 2: handler(0.05)
            case 3: handler(-0.05)
            default: break
            }
        }
    }

    func stop() {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
    }

    deinit { stop() }
}
