import AppKit

final class MediaKeyMonitor {
    private var eventMonitor: Any?
    private var localMonitor: Any?

    var isActive: Bool { eventMonitor != nil }

    func start(handler: @escaping (Double) -> Void) {
        guard eventMonitor == nil else { return }
        let handle: (NSEvent) -> Void = { event in
            guard event.subtype.rawValue == 8 else { return }
            let data = event.data1
            let keyCode = (data >> 16) & 0xFFFF
            let keyState = (data >> 8) & 0xFF
            guard keyState == 0x0A else { return }
            switch keyCode {
            case 2: handler(1)
            case 3: handler(-1)
            default: break
            }
        }
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined, handler: handle)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { event in
            handle(event)
            return event
        }
    }

    func stop() {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
        eventMonitor = nil
    }

    deinit { stop() }
}
