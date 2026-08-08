import AppKit
import Defaults
import Observation
import SwiftUI

@MainActor
final class DialMenuController {
    static let shared = DialMenuController()

    private var controller: NSWindowController?
    private var isObserving = false
    private let cursorHider = CursorHidingOverlayController()
    #if DEBUG
        private var testPresentationPoint: CGPoint?
    #endif

    private init() {}

    func start() {
        guard !isObserving else { return }
        isObserving = true
        observeVisibility()
    }

    func stop() {
        isObserving = false
        close()
    }

    #if DEBUG
        func setTestPresentationPoint(_ point: CGPoint?) {
            testPresentationPoint = point
            if let panel = controller?.window, panel.isVisible {
                position(panel)
            }
        }

        var isCursorHidingForTesting: Bool {
            cursorHider.isCursorHiddenForTesting
        }
    #endif

    private func observeVisibility() {
        guard isObserving else { return }
        withObservationTracking {
            _ = ActionRouter.shared.menuIsPresented
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if ActionRouter.shared.menuIsPresented {
                    open()
                } else {
                    close()
                }
                observeVisibility()
            }
        }
    }

    private func open() {
        let panel = controller?.window ?? makePanel()
        position(panel)
        panel.orderFrontRegardless()
        cursorHider.start(tracking: panel)
        WindowEffects.setBackgroundBlur(16, on: panel)
    }

    private func close() {
        cursorHider.stop()
        controller?.window?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = ActivePanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.contentView = NSHostingView(rootView: DialMenuView())
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.cornerRadius = 100
        panel.contentView?.layer?.masksToBounds = true
        panel.setContentSize(.init(width: 200, height: 200))
        controller = NSWindowController(window: panel)
        return panel
    }

    private func position(_ panel: NSWindow) {
        let size = panel.frame.size
        let targetPoint = targetPoint()

        let screen = NSScreen.screens.first(where: { $0.frame.contains(targetPoint) }) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? .zero
        let proposed = CGPoint(x: targetPoint.x - size.width / 2, y: targetPoint.y - size.height / 2)
        let origin = CGPoint(
            x: min(max(proposed.x, visibleFrame.minX), visibleFrame.maxX - size.width),
            y: min(max(proposed.y, visibleFrame.minY), visibleFrame.maxY - size.height)
        )
        panel.setFrameOrigin(origin)
    }

    private func targetPoint() -> CGPoint {
        #if DEBUG
            if let testPresentationPoint {
                return testPresentationPoint
            }
        #endif
        if Defaults[.dialMenuAtCursor] {
            return NSEvent.mouseLocation
        }
        return NSScreen.main.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
            ?? NSEvent.mouseLocation
    }
}
