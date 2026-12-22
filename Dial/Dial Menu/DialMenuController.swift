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
    private var selectionTask: Task<Void, Never>?
    private var idleDeadline = ContinuousClock.now
    private var anchor: CGPoint?
    private var positionedBrightnessDisplayID: CGDirectDisplayID?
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
                positionedBrightnessDisplayID = nil
                position(panel, around: targetPoint())
            }
        }

        var isCursorHidingForTesting: Bool { cursorHider.isCursorHiddenForTesting }
        var isPanelVisibleForTesting: Bool { panel?.isVisible == true }
        var isContentPresentedForTesting: Bool { visibility.isPresented }
        var panelFrameForTesting: CGRect? { panel?.frame }
        var hudForTesting: ActionHUD? { visibility.hud }
        var exitingMenuForTesting: ActionSelection? { visibility.exitingMenu }
    #endif

    func buttonChanged(pressed: Bool) {
        if pressed { cancelSelectionHUD() }
        guard visibility.buttonDown != pressed else { return }
        visibility.buttonDown = pressed
        guard visibility.hud != nil, panel?.isVisible == true else { return }
        if pressed {
            cancelDismissal()
        } else {
            scheduleDismissal()
        }
    }

    func scheduleSelectionHUD() {
        cancelSelectionHUD()
        guard let id = router.currentAction?.id else { return }
        if visibility.hud != nil, panel?.isVisible == true { close() }
        let delay = DialController.doubleTapInterval
        selectionTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled, let self else { return }
            selectionTask = nil
            guard let action = router.currentAction, action.id == id, !visibility.buttonDown else { return }
            showHUD(.symbol(action.symbol, label: action.name))
        }
    }

    func cancelSelectionHUD() {
        selectionTask?.cancel()
        selectionTask = nil
    }

    func showHUD(_ hud: ActionHUD?) {
        cancelSelectionHUD()
        guard !router.menuIsPresented else { return }
        guard let hud else {
            if visibility.hud != nil, panel?.isVisible == true { close() }
            return
        }
        let continuing = visibility.hud != nil && panel?.isVisible == true
        if continuing, visibility.isPresented,
           case let .gauge(current) = visibility.hud, case let .gauge(next) = hud,
           case .volume = current.icon, case .volume = next.icon,
           current.value == next.value, current.muted == next.muted,
           current.displayID == next.displayID {
            scheduleDismissal()
            return
        }
        let panel = panel ?? makePanel()
        if continuing, visibility.isPresented {
            visibility.hud = hud
        } else {
            prepareContent(hud, in: panel)
        }
        let displayID = hud.brightnessDisplayID
        if DialMenuGeometry.shouldPositionBrightnessHUD(
            on: displayID,
            lastPositionedOn: positionedBrightnessDisplayID,
            continuing: continuing
        ), let displayID, let screen = screen(for: displayID) {
            positionHUD(panel, on: screen)
            positionedBrightnessDisplayID = displayID
        } else if !continuing {
            positionedBrightnessDisplayID = nil
            let point = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
            positionHUD(panel, on: screen)
        }
        if !continuing {
            present(panel)
        } else if !visibility.isPresented {
            transitionTask?.cancel()
            visibility.isPresented = true
        }
        scheduleDismissal()
    }

    @discardableResult
    func rotationContinued() -> Bool {
        cancelSelectionHUD()
        guard visibility.isPresented, case .gauge = visibility.hud else { return false }
        scheduleDismissal()
        return true
    }

    private func cancelDismissal() {
        idleTask?.cancel()
        idleTask = nil
    }

    private func scheduleDismissal() {
        guard !visibility.buttonDown else { return }
        idleDeadline = .now + ActionHUDTiming.idle
        guard idleTask == nil else { return }
        idleTask = Task { [weak self] in
            while let deadline = self?.idleDeadline, deadline > .now {
                try? await Task.sleep(until: deadline, clock: .continuous)
                guard !Task.isCancelled else { return }
            }
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    func openMenu() {
        cancelSelectionHUD()
        cancelDismissal()
        let panel = panel ?? makePanel()
        let target = targetPoint()
        // A tap preview lives near the screen edge; it must not override the menu anchor.
        let inPlace: Bool = if case .symbol = visibility.hud {
            false
        } else {
            visibility.hud != nil && panel.isVisible && panel.screen?.frame.contains(target) == true
        }
        if inPlace, visibility.isPresented {
            visibility.hud = nil
        } else {
            prepareContent(nil, in: panel)
        }
        if !inPlace {
            positionedBrightnessDisplayID = nil
            position(panel, around: target)
        }
        present(panel)
        cursorHider.start(tracking: panel, inset: DialMenuLayout.shadowPadding)
    }

    /// The panel is reused. Resolve the next symbol and ring before animating its entrance.
    private func prepareContent(_ hud: ActionHUD?, in panel: NSPanel) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            visibility.exitingMenu = nil
            visibility.hud = hud
            panel.contentView?.layoutSubtreeIfNeeded()
        }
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

    func closeMenu(showing selection: ActionSelection) {
        // Routing has already returned to the active tool. Keep the highlighted item until orderOut.
        visibility.exitingMenu = selection
        close()
    }

    private func close() {
        cancelSelectionHUD()
        cursorHider.stop()
        cancelDismissal()
        transitionTask?.cancel()
        visibility.isPresented = false
        transitionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
            self?.visibility.exitingMenu = nil
        }
    }

    func cancel() {
        cancelSelectionHUD()
        visibility.buttonDown = false
        cursorHider.stop()
        cancelDismissal()
        transitionTask?.cancel()
        visibility.isPresented = false
        panel?.orderOut(nil)
        visibility.exitingMenu = nil
        visibility.hud = nil
        anchor = nil
        positionedBrightnessDisplayID = nil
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

    private func positionHUD(_ panel: NSWindow, on screen: NSScreen?) {
        let visibleFrame = screen?.visibleFrame ?? .zero
        let target = DialMenuGeometry.hudTarget(
            in: visibleFrame,
            panelHeight: panel.frame.height,
            stageSize: Defaults[.dialMenuStageSize]
        )
        position(panel, around: target, within: visibleFrame)
    }

    private func position(_ panel: NSWindow, around target: CGPoint, within visibleFrame: CGRect? = nil) {
        anchor = target
        let size = panel.frame.size
        let screen = NSScreen.screens.first(where: { $0.frame.contains(target) }) ?? NSScreen.main
        let frame = visibleFrame ?? screen?.visibleFrame ?? .zero
        let origin = DialMenuGeometry.clampedOrigin(around: target, size: size, within: frame)
        guard panel.frame.origin != origin else { return }
        panel.setFrameOrigin(origin)
    }

    private func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return CGDirectDisplayID(number.uint32Value) == displayID
        }
    }

    private func targetPoint() -> CGPoint {
        #if DEBUG
            if let testPresentationPoint { return testPresentationPoint }
        #endif
        if Defaults[.dialMenuAtCursor] { return NSEvent.mouseLocation }
        return NSScreen.main.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? NSEvent.mouseLocation
    }
}

private extension ActionHUD {
    var brightnessDisplayID: CGDirectDisplayID? {
        guard case let .gauge(gauge) = self else { return nil }
        return gauge.displayID
    }
}

nonisolated extension DialMenuGeometry {
    static func shouldPositionBrightnessHUD(
        on displayID: CGDirectDisplayID?,
        lastPositionedOn positionedDisplayID: CGDirectDisplayID?,
        continuing: Bool
    ) -> Bool {
        guard let displayID else { return false }
        return !continuing || displayID != positionedDisplayID
    }

    static func hudTarget(in visibleFrame: CGRect, panelHeight: CGFloat, stageSize: CGFloat) -> CGPoint {
        // Reserve the full menu footprint so expanding never pushes the stage upward.
        let centerY = visibleFrame.minY + max(panelHeight / 2, stageSize / 2 + 48) + 24
        return CGPoint(x: visibleFrame.midX, y: centerY)
    }

    static func clampedOrigin(around target: CGPoint, size: CGSize, within visibleFrame: CGRect) -> CGPoint {
        let proposed = CGPoint(x: target.x - size.width / 2, y: target.y - size.height / 2)
        return CGPoint(
            x: min(max(proposed.x, visibleFrame.minX), visibleFrame.maxX - size.width),
            y: min(max(proposed.y, visibleFrame.minY), visibleFrame.maxY - size.height)
        )
    }
}
