import AppKit
import Defaults
import Observation
import SwiftUI

@MainActor
final class DialMenuController {
    static let shared = DialMenuController()

    private var controller: NSWindowController?
    private var isObserving = false
    private let cursorHider = BackgroundCursorController()
    private let visibility = DialMenuVisibilityState()
    private var sizingObservationTask: Task<Void, Never>?
    private var transitionTask: Task<Void, Never>?
    #if DEBUG
        private var testPresentationPoint: CGPoint?
    #endif

    private init() {}

    func start() {
        guard !isObserving else { return }
        isObserving = true
        observeSizing()
        observeVisibility()
    }

    func stop() {
        isObserving = false
        sizingObservationTask?.cancel()
        sizingObservationTask = nil
        close(animated: false)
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

        var isPanelVisibleForTesting: Bool {
            controller?.window?.isVisible == true
        }

        var isContentPresentedForTesting: Bool {
            visibility.isPresented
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
        transitionTask?.cancel()
        let panel = controller?.window ?? makePanel()
        let wasVisible = panel.isVisible
        if !wasVisible {
            visibility.isPresented = false
        }
        position(panel)
        panel.orderFrontRegardless()
        cursorHider.start(tracking: panel, inset: DialMenuLayout.shadowPadding)

        if wasVisible {
            visibility.isPresented = true
        } else {
            transitionTask = Task { [weak self] in
                await Task.yield()
                guard !Task.isCancelled,
                      ActionRouter.shared.menuIsPresented,
                      let self
                else { return }
                visibility.isPresented = true
            }
        }
    }

    private func close(animated: Bool = true) {
        cursorHider.stop()
        transitionTask?.cancel()
        visibility.isPresented = false

        guard animated else {
            controller?.window?.orderOut(nil)
            return
        }

        transitionTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(200))
            } catch {
                return
            }
            guard !Task.isCancelled,
                  !ActionRouter.shared.menuIsPresented,
                  let self
            else { return }
            controller?.window?.orderOut(nil)
        }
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
        panel.contentView = NSHostingView(
            rootView: DialMenuView(visibility: visibility)
                .padding(DialMenuLayout.shadowPadding)
        )
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.masksToBounds = false
        resize(panel)
        controller = NSWindowController(window: panel)
        return panel
    }

    private func observeSizing() {
        sizingObservationTask?.cancel()
        sizingObservationTask = Task { [weak self] in
            guard let self else { return }
            for await _ in Defaults.updates(.dialMenuStageSize, .dialMenuThickness) {
                guard !Task.isCancelled else { return }
                guard let panel = controller?.window else { continue }
                let target = targetPoint()
                resize(panel)
                position(panel, around: target)
            }
        }
    }

    private func resize(_ panel: NSWindow) {
        let size = DialMenuLayout.windowSize(
            stageSize: Defaults[.dialMenuStageSize],
            ringThickness: Defaults[.dialMenuThickness]
        )
        panel.setContentSize(.init(width: size, height: size))
    }

    private func position(_ panel: NSWindow, around target: CGPoint? = nil) {
        let size = panel.frame.size
        let targetPoint = target ?? targetPoint()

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
