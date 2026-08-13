import AppKit

@MainActor
protocol ApplicationSwitcherDismissalMonitoring: AnyObject {
    func start(onDismissal: @escaping @MainActor () -> Void)
    func stop()
}

@MainActor
final class GlobalApplicationSwitcherDismissalMonitor: ApplicationSwitcherDismissalMonitoring {
    private var monitor: Any?

    func start(onDismissal: @escaping @MainActor () -> Void) {
        stop()
        let events: NSEvent.EventTypeMask = [
            .keyDown,
            .flagsChanged,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown
        ]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { event in
            guard Self.indicatesDismissal(event) else { return }
            Task { @MainActor in
                onDismissal()
            }
        }
    }

    func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }

    private static func indicatesDismissal(_ event: NSEvent) -> Bool {
        switch event.type {
        case .keyDown:
            event.keyCode != 0x30
        case .flagsChanged:
            !event.modifierFlags.contains(.command)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            true
        default:
            false
        }
    }
}
