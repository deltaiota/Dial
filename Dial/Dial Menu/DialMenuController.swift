import AppKit
import Defaults
import SwiftUI

@MainActor
final class DialMenuController {
    static let shared = DialMenuController(router: .shared)

    private let router: ActionRouter
    private let cursorHider = BackgroundCursorController()
    private let visibility = DialMenuVisibilityState()
    private var panel: ActivePanel?
    private var sizingObservationTask: Task<Void, Never>?
    private var transitionTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var anchor: CGPoint?
    #if DEBUG
        private var testPresentationPoint: CGPoint?
    #endif

    init(router: ActionRouter) {
        self.router = router
    }

    func start() {
        guard sizingObservationTask == nil else { return }
        router.presentation = self
        sizingObservationTask = Task { [weak self] in
            for await _ in Defaults.updates(.dialMenuStageSize, .dialMenuThickness) {
                guard !Task.isCancelled, let self else { return }
                guard let panel, let anchor else { continue }
                resize(panel)
                position(panel, around: anchor)
            }
        }
    }

    func stop() {
        router.presentation = nil
        sizingObservationTask?.cancel()
        sizingObservationTask = nil
        cancel()
    }

    #if DEBUG
        func setTestPresentationPoint(_ point: CGPoint?) {
            testPresentationPoint = point
            if let panel, panel.isVisible {
                position(panel, around: targetPoint())
            }
        }

        var isCursorHidingForTesting: Bool { cursorHider.isCursorHiddenForTesting }
        var isPanelVisibleForTesting: Bool { panel?.isVisible == true }
        var isContentPresentedForTesting: Bool { visibility.isPresented }
        var panelFrameForTesting: CGRect? { panel?.frame }
        var hudForTesting: ActionHUD? { visibility.hud }
    #endif

    func buttonChanged(pressed: Bool) {
        guard visibility.buttonDown != pressed else { return }
        visibility.buttonDown = pressed
        guard visibility.hud != nil, panel?.isVisible == true else { return }
        if pressed {
            idleTask?.cancel()
            transitionTask?.cancel()
            visibility.isPresented = true
        } else {
            scheduleDismissal()
        }
    }

    func showHUD(_ hud: ActionHUD?) {
        guard !router.menuIsPresented else { return }
        guard let hud else {
            if visibility.hud != nil, panel?.isVisible == true { close() }
            return
        }
        let continuing = visibility.hud != nil && panel?.isVisible == true
        visibility.hud = hud
        if !continuing {
            let panel = panel ?? makePanel()
            let point = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
            let frame = screen?.visibleFrame ?? .zero
            // Reserve the full menu footprint so expanding never pushes the stage upward.
            let centerY = frame.minY + max(panel.frame.height / 2, Defaults[.dialMenuStageSize] / 2 + 48) + 24
            position(panel, around: CGPoint(x: frame.midX, y: centerY))
            present(panel)
        } else if !visibility.isPresented {
            transitionTask?.cancel()
            visibility.isPresented = true
        }
        scheduleDismissal()
    }

    private func scheduleDismissal() {
        idleTask?.cancel()
        guard !visibility.buttonDown else { return }
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    func openMenu() {
        idleTask?.cancel()
        let panel = panel ?? makePanel()
        let target = targetPoint()
        let inPlace = visibility.hud != nil && panel.isVisible && panel.screen?.frame.contains(target) == true
        visibility.hud = nil
        if !inPlace { position(panel, around: target) }
        present(panel)
        cursorHider.start(tracking: panel, inset: DialMenuLayout.shadowPadding)
    }

    private func present(_ panel: NSPanel) {
        transitionTask?.cancel()
        guard !panel.isVisible else {
            visibility.isPresented = true
            return
        }
        panel.orderFrontRegardless()
        transitionTask = Task { [weak self] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            self?.visibility.isPresented = true
        }
    }

    func close() {
        cursorHider.stop()
        idleTask?.cancel()
        transitionTask?.cancel()
        visibility.isPresented = false
        transitionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
        }
    }

    func cancel() {
        visibility.buttonDown = false
        cursorHider.stop()
        idleTask?.cancel()
        transitionTask?.cancel()
        visibility.isPresented = false
        panel?.orderOut(nil)
        visibility.hud = nil
        anchor = nil
    }

    private func makePanel() -> ActivePanel {
        let panel = ActivePanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.contentView = NSHostingView(
            rootView: DialMenuView(router: router, visibility: visibility)
                .padding(DialMenuLayout.shadowPadding)
        )
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.masksToBounds = false
        resize(panel)
        self.panel = panel
        return panel
    }

    private func resize(_ panel: NSWindow) {
        let size = DialMenuLayout.windowSize(
            stageSize: Defaults[.dialMenuStageSize],
            ringThickness: Defaults[.dialMenuThickness]
        )
        panel.setContentSize(.init(width: size, height: size))
    }

    private func position(_ panel: NSWindow, around target: CGPoint) {
        anchor = target
        let size = panel.frame.size
        let screen = NSScreen.screens.first(where: { $0.frame.contains(target) }) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? .zero
        let proposed = CGPoint(x: target.x - size.width / 2, y: target.y - size.height / 2)
        let origin = CGPoint(
            x: min(max(proposed.x, visibleFrame.minX), visibleFrame.maxX - size.width),
            y: min(max(proposed.y, visibleFrame.minY), visibleFrame.maxY - size.height)
        )
        panel.setFrameOrigin(origin)
    }

    private func targetPoint() -> CGPoint {
        #if DEBUG
            if let testPresentationPoint { return testPresentationPoint }
        #endif
        if Defaults[.dialMenuAtCursor] { return NSEvent.mouseLocation }
        return NSScreen.main.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? NSEvent.mouseLocation
    }
}
