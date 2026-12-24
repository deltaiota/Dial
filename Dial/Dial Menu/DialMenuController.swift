import AppKit
import Defaults
import SwiftUI

@MainActor
final class DialMenuController {
    static let shared = DialMenuController(router: .shared)

    private let router: ActionRouter
    private let cursorHider = BackgroundCursorController()
    private let visibility = DialMenuVisibilityState()
    private lazy var menuMotion = RotationSession<Void> { [weak self] _ in
        self?.visibility.detentFraction = 0
    }

    private var panel: ActivePanel?
    private var sizingObservationTask: Task<Void, Never>?
    private var screenParametersObservationTask: Task<Void, Never>?
    private var transitionTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var idleDeadline = ContinuousClock.now
    private var anchor: (display: CGDirectDisplayID, local: CGPoint, position: HUDPosition)?
    private var positionedBrightnessDisplayID: CGDirectDisplayID?
    private var penMonitor: Any?
    private var penNearby = false
    private var usingPen = false
    #if DEBUG
        private var testPresentationPoint: CGPoint?
    #endif

    init(router: ActionRouter) {
        self.router = router
    }

    func start() {
        guard sizingObservationTask == nil else { return }
        router.presentation = self
        penMonitor = NSEvent.addGlobalMonitorForEvents(matching: .tabletProximity) { [weak self] event in
            self?.penNearby = event.isEnteringProximity && event.pointingDeviceType != .cursor
        }
        sizingObservationTask = Task { [weak self] in
            for await _ in Defaults.updates(.dialMenuStageSize, .dialMenuThickness) {
                guard !Task.isCancelled, let self else { return }
                guard let panel else { continue }
                resize(panel)
                repositionForScreenChange()
            }
        }
        screenParametersObservationTask = Task { [weak self] in
            let changes = NotificationCenter.default.notifications(
                named: NSApplication.didChangeScreenParametersNotification
            )
            for await _ in changes {
                guard !Task.isCancelled, let self else { return }
                repositionForScreenChange()
            }
        }
    }

    func stop() {
        router.presentation = nil
        if let penMonitor { NSEvent.removeMonitor(penMonitor) }
        penMonitor = nil
        penNearby = false
        sizingObservationTask?.cancel()
        sizingObservationTask = nil
        screenParametersObservationTask?.cancel()
        screenParametersObservationTask = nil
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
        var detentFractionForTesting: Double { visibility.detentFraction }
    #endif

    func trackMenu(fraction: Double) {
        guard router.menuIsPresented, router.actions.count > 1 else { return }
        menuMotion.update(pressed: false) {}
        visibility.detentFraction = fraction
    }

    func trackAction(fraction: Double, steps: Int, initialHUD: @autoclosure () -> ActionHUD?) {
        guard !router.menuIsPresented else { return }
        if visibility.isPresented, visibility.hud?.showsDetents == true {
            scheduleDismissal()
        } else if steps == 0, fraction != 0, let hud = initialHUD() {
            showHUD(hud)
        }
        visibility.detentFraction = fraction
        if steps != 0 { visibility.detentDelta = steps }
    }

    func settleDetent() {
        menuMotion.cancel()
        visibility.detentFraction = 0
        visibility.detentDelta = 0
    }

    func buttonChanged(pressed: Bool) {
        if pressed { settleDetent() }
        guard visibility.buttonDown != pressed else { return }
        visibility.buttonDown = pressed
        guard visibility.hud != nil, panel?.isVisible == true else { return }
        if pressed {
            cancelDismissal()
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
        let resized = visibility.hud?.usesOuterPlate != hud.usesOuterPlate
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
        if DialMenuPlacement.shouldPositionBrightnessHUD(
            on: displayID,
            lastPositionedOn: positionedBrightnessDisplayID,
            continuing: continuing
        ), let displayID, let screen = screen(for: displayID) {
            positionHUD(panel, on: screen)
            positionedBrightnessDisplayID = displayID
        } else if !continuing || (displayID == nil && positionedBrightnessDisplayID != nil) {
            positionedBrightnessDisplayID = nil
            positionHUD(panel, on: nil)
        } else if resized {
            repositionForScreenChange()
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

    func armMenuDismissal() {
        visibility.dismissalArmed = true
    }

    func openMenu() {
        settleDetent()
        visibility.dismissalArmed = false
        cancelDismissal()
        let panel = panel ?? makePanel()
        let target = targetPoint()
        let old = panel.frame
        let wasHUD = visibility.hud != nil && visibility.isPresented && panel.isVisible
        let sameScreen = panel.screen?.frame.contains(target) == true
        positionedBrightnessDisplayID = nil
        usingPen = penNearby && Defaults[.dialMenuAtCursor]
        if wasHUD, sameScreen {
            visibility.hud = nil
        } else {
            prepareContent(nil, in: panel)
        }
        position(panel, around: target)
        let delta = CGSize(width: old.midX - panel.frame.midX, height: panel.frame.midY - old.midY)
        if wasHUD, sameScreen, hypot(delta.width, delta.height) <= Defaults[.dialMenuThickness] + DialMenuLayout.shadowPadding, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            visibility.offset = delta
            panel.contentView?.layoutSubtreeIfNeeded()
            withAnimation(.smooth(duration: 0.24)) { visibility.offset = .zero }
        }
        present(panel)
        if !usingPen { cursorHider.start(tracking: panel, inset: DialMenuLayout.shadowPadding) }
    }

    /// The panel is reused. Resolve the next symbol and ring before animating its entrance.
    private func prepareContent(_ hud: ActionHUD?, in panel: NSPanel) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            visibility.exitingMenu = nil
            visibility.dismissalArmed = false
            visibility.hud = hud
            panel.contentView?.layoutSubtreeIfNeeded()
        }
    }

    func trackEdgeRotation(_ tenths: Int) {
        guard visibility.isPresented, visibility.snap != nil, tenths != 0 else { return }
        visibility.flow.rotate(tenths: tenths)
    }

    private func present(_ panel: NSPanel) {
        transitionTask?.cancel()
        guard !panel.isVisible else {
            visibility.isPresented = true
            return
        }
        panel.contentView?.layoutSubtreeIfNeeded()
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
        settleDetent()
        cursorHider.stop()
        cancelDismissal()
        transitionTask?.cancel()
        visibility.isPresented = false
        transitionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
            self?.visibility.exitingMenu = nil
            self?.visibility.dismissalArmed = false
        }
    }

    func cancel() {
        settleDetent()
        visibility.buttonDown = false
        cursorHider.stop()
        cancelDismissal()
        transitionTask?.cancel()
        visibility.isPresented = false
        panel?.orderOut(nil)
        visibility.exitingMenu = nil
        visibility.dismissalArmed = false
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
        usingPen = penNearby && screen == nil
        position(panel, around: NSEvent.mouseLocation, on: screen, mode: usingPen ? .cursor : Defaults[.hudPosition])
    }

    private func position(_ panel: NSWindow, around point: CGPoint, on display: NSScreen? = nil, mode: HUDPosition = .cursor) {
        guard let screen = display ?? NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
        let local = CGPoint(x: point.x - screen.frame.minX, y: point.y - screen.frame.minY)
        anchor = (id.uint32Value, local, mode)
        let frame = screen.visibleFrame
        let target = DialMenuPlacement.target(
            mode, in: frame, cursor: screen.frame.contains(point) ? point : CGPoint(x: frame.midX, y: frame.midY),
            height: panel.frame.height, stage: Defaults[.dialMenuStageSize]
        )
        let radius = visibility.hud?.usesOuterPlate == false ? Defaults[.dialMenuStageSize] / 2 : panel.frame.width / 2 - DialMenuLayout.shadowPadding
        let center = DialMenuPlacement.center(at: target, radius: radius, in: frame, pen: usingPen)
        visibility.snap = .init(center: center, radius: radius, frame: frame)
        let origin = CGPoint(x: center.x - panel.frame.width / 2, y: center.y - panel.frame.height / 2)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }

    private func repositionForScreenChange() {
        guard let panel, panel.isVisible, let anchor,
              let display = screen(for: positionedBrightnessDisplayID ?? anchor.display) ?? NSScreen.main else { return }
        let point = CGPoint(x: display.frame.minX + anchor.local.x, y: display.frame.minY + anchor.local.y)
        position(panel, around: point, on: display, mode: anchor.position)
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
        let point = NSEvent.mouseLocation
        func snapshot(_ screen: NSScreen) -> DialMenuPlacement.Screen {
            .init(frame: screen.frame, visibleFrame: screen.visibleFrame)
        }
        let frame = DialMenuPlacement.visibleFrame(
            containing: point, screens: NSScreen.screens.map(snapshot), fallback: NSScreen.main.map(snapshot)
        )
        return frame.map { CGPoint(x: $0.midX, y: $0.midY) } ?? point
    }
}

private extension ActionHUD {
    var showsDetents: Bool {
        switch self {
        case .selector, .steps: true
        default: false
        }
    }

    var brightnessDisplayID: CGDirectDisplayID? {
        guard case let .gauge(gauge) = self else { return nil }
        return gauge.displayID
    }
}
