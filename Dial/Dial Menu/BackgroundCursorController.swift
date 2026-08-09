import AppKit
import Darwin

@MainActor
private enum BackgroundCursorAPI {
    private typealias DefaultConnection = @convention(c) () -> Int32
    private typealias SetConnectionProperty = @convention(c) (
        Int32,
        Int32,
        UnsafeRawPointer,
        UnsafeRawPointer
    ) -> CGError

    private static let coreGraphics = dlopen(
        "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
        RTLD_LAZY | RTLD_LOCAL
    )

    static func enable() -> Bool {
        guard let coreGraphics,
              let defaultConnectionSymbol = dlsym(coreGraphics, "_CGSDefaultConnection"),
              let setPropertySymbol = dlsym(coreGraphics, "CGSSetConnectionProperty")
        else {
            return false
        }

        let defaultConnection = unsafeBitCast(defaultConnectionSymbol, to: DefaultConnection.self)
        let setProperty = unsafeBitCast(setPropertySymbol, to: SetConnectionProperty.self)
        let connection = defaultConnection()
        let key = "SetsCursorInBackground" as CFString
        let result = setProperty(
            connection,
            connection,
            Unmanaged.passUnretained(key).toOpaque(),
            Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
        )
        return result == .success
    }
}

@MainActor
final class BackgroundCursorController {
    private weak var trackedWindow: NSWindow?
    private var trackedWindowInset: CGFloat = 0
    private var eventMonitors: [Any] = []
    private var cursorIsHidden = false
    private(set) var backgroundUpdatesEnabled = false

    func start(tracking window: NSWindow, inset: CGFloat = 0) {
        stop()
        backgroundUpdatesEnabled = BackgroundCursorAPI.enable()
        trackedWindow = window
        trackedWindowInset = inset
        update()

        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.update()
            }
        }) {
            eventMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            self?.update()
            return event
        }) {
            eventMonitors.append(monitor)
        }
    }

    func stop() {
        eventMonitors.forEach(NSEvent.removeMonitor)
        eventMonitors.removeAll()
        trackedWindow = nil
        trackedWindowInset = 0
        setCursorHidden(false)
    }

    #if DEBUG
        var isCursorHiddenForTesting: Bool {
            cursorIsHidden
        }
    #endif

    private func update() {
        guard let trackedWindow, trackedWindow.isVisible else {
            setCursorHidden(false)
            return
        }

        setCursorHidden(
            Self.shouldHideCursor(
                at: NSEvent.mouseLocation,
                within: trackedWindow.frame.insetBy(dx: trackedWindowInset, dy: trackedWindowInset)
            )
        )
    }

    private func setCursorHidden(_ hidden: Bool) {
        guard hidden != cursorIsHidden else { return }
        cursorIsHidden = hidden
        if hidden {
            NSCursor.hide()
        } else {
            NSCursor.unhide()
        }
    }

    nonisolated static func shouldHideCursor(at point: CGPoint, within frame: CGRect) -> Bool {
        let radius = min(frame.width, frame.height) / 2
        let distance = hypot(point.x - frame.midX, point.y - frame.midY)
        return distance <= radius
    }
}
