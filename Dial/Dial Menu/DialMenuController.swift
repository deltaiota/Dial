import AppKit
import Defaults
import Observation
import SwiftUI

@MainActor
final class DialMenuController {
    static let shared = DialMenuController()

    private var controller: NSWindowController?
    private var isObserving = false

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
        WindowEffects.setBackgroundBlur(16, on: panel)
    }

    private func close() {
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
        panel.contentView?.layer?.cornerRadius = 50
        panel.contentView?.layer?.masksToBounds = true
        panel.setContentSize(.init(width: 100, height: 100))
        controller = NSWindowController(window: panel)
        return panel
    }

    private func position(_ panel: NSWindow) {
        let size = panel.frame.size
        let targetPoint: CGPoint = if Defaults[.dialMenuAtCursor] {
            NSEvent.mouseLocation
        } else {
            NSScreen.main.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? NSEvent.mouseLocation
        }

        let screen = NSScreen.screens.first(where: { $0.frame.contains(targetPoint) }) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? .zero
        let proposed = CGPoint(x: targetPoint.x - size.width / 2, y: targetPoint.y - size.height / 2)
        let origin = CGPoint(
            x: min(max(proposed.x, visibleFrame.minX), visibleFrame.maxX - size.width),
            y: min(max(proposed.y, visibleFrame.minY), visibleFrame.maxY - size.height)
        )
        panel.setFrameOrigin(origin)
    }
}
