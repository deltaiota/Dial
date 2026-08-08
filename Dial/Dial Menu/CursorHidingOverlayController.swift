import AppKit
import SwiftUI

private enum DialMenuCursor {
    @MainActor static let hidden = NSCursor(
        image: NSImage(size: NSSize(width: 1, height: 1), flipped: false) { _ in true },
        hotSpot: .zero
    )
}

@MainActor
private final class CursorHidingView: NSView {
    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: DialMenuCursor.hidden)
    }

    override func cursorUpdate(with event: NSEvent) {
        DialMenuCursor.hidden.set()
    }
}

@MainActor
final class CursorHidingPanel: NSPanel {
    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    var willForwardEvent: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        guard Self.shouldForward(event.type), let cgEvent = event.cgEvent else {
            super.sendEvent(event)
            return
        }
        willForwardEvent?()
        orderOut(nil)
        cgEvent.post(tap: .cghidEventTap)
    }

    nonisolated static func shouldForward(_ type: NSEvent.EventType) -> Bool {
        switch type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged,
             .rightMouseDown, .rightMouseUp, .rightMouseDragged,
             .otherMouseDown, .otherMouseUp, .otherMouseDragged,
             .scrollWheel:
            true
        default:
            false
        }
    }
}

@MainActor
final class CursorHidingOverlayController {
    private weak var trackedWindow: NSWindow?
    private let panel: CursorHidingPanel
    private var eventMonitors: [Any] = []
    private var cursorIsHidden = false

    init() {
        let panel = CursorHidingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 6, height: 6),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.contentView = CursorHidingView(frame: panel.contentRect(forFrameRect: panel.frame))
        self.panel = panel
        panel.willForwardEvent = { [weak self] in
            self?.setCursorHidden(false)
        }
    }

    func start(tracking window: NSWindow) {
        stop()
        trackedWindow = window
        update()

        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.update()
            }
        } {
            eventMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            self?.update()
            return event
        } {
            eventMonitors.append(monitor)
        }
    }

    func stop() {
        eventMonitors.forEach(NSEvent.removeMonitor)
        eventMonitors.removeAll()
        trackedWindow = nil
        setCursorHidden(false)
        panel.orderOut(nil)
    }

    #if DEBUG
        var isCursorHiddenForTesting: Bool {
            cursorIsHidden
        }
    #endif

    private func update() {
        guard let trackedWindow, trackedWindow.isVisible else {
            setCursorHidden(false)
            panel.orderOut(nil)
            return
        }

        let point = NSEvent.mouseLocation
        guard Self.shouldHideCursor(at: point, within: trackedWindow.frame) else {
            setCursorHidden(false)
            panel.orderOut(nil)
            return
        }

        let size = panel.frame.size
        panel.setFrameOrigin(CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
        panel.orderFrontRegardless()
        if let contentView = panel.contentView {
            panel.invalidateCursorRects(for: contentView)
        }
        setCursorHidden(true)
    }

    private func setCursorHidden(_ hidden: Bool) {
        if hidden {
            DialMenuCursor.hidden.set()
            cursorIsHidden = true
        } else if cursorIsHidden {
            NSCursor.arrow.set()
            cursorIsHidden = false
        }
    }

    nonisolated static func shouldHideCursor(at point: CGPoint, within frame: CGRect) -> Bool {
        let radius = min(frame.width, frame.height) / 2
        let distance = hypot(point.x - frame.midX, point.y - frame.midY)
        return distance <= radius
    }
}
