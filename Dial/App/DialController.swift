import AppKit
import Defaults
import DialAdapterKit
import Foundation

@MainActor
final class DialController {
    static let shared = DialController()

    let device: SurfaceDialDevice
    let router: ActionRouter
    let applicationObserver: FrontmostApplicationObserver

    private let recognizer: DialGestureRecognizer
    private var isRunning = false
    private var onboardingCapture: OnboardingInputCapture?
    private var wakeObserver: NSObjectProtocol?
    #if DEBUG
        private weak var debugCapture: DialInputInspectorModel?
    #endif

    private init(
        device: SurfaceDialDevice = .shared,
        router: ActionRouter = .shared,
        applicationObserver: FrontmostApplicationObserver = .init()
    ) {
        self.device = device
        self.router = router
        self.applicationObserver = applicationObserver
        self.recognizer = Self.makeRecognizer(router: router)

        recognizer.buttonChanged = { [weak self] pressed in
            guard self?.onboardingCapture == nil else { return }
            #if DEBUG
                if self?.debugCapture != nil { return }
            #endif
            self?.router.buttonChanged(pressed: pressed)
        }
        recognizer.menuProgress = { [weak self] fraction in
            guard self?.onboardingCapture == nil else { return }
            #if DEBUG
                if self?.debugCapture != nil { return }
            #endif
            self?.router.presentation?.trackMenu(fraction: fraction)
        }
        recognizer.handler = { [weak self] gesture in
            self?.handle(gesture)
        }
        #if DEBUG
            device.onRawReport = { [weak self] report in
                guard let model = self?.debugCapture, !model.isReplaying else { return }
                model.receiveLiveReport(report)
            }
        #endif
        device.onReport = { [weak self] report in
            #if DEBUG
                if self?.debugCapture?.isReplaying == true { return }
            #endif
            if let capture = self?.onboardingCapture {
                capture.receive(report)
                return
            }
            self?.recognizer.process(report)
            self?.router.presentation?.trackEdgeRotation(report.rotationTenths)
        }
        device.onDisconnect = { [weak self] in
            self?.onboardingCapture?.reset()
            self?.recognizer.cancel()
        }
        device.onInputDelay = { [weak self] in
            guard let self else { return }
            if let onboardingCapture { onboardingCapture.reset(); return }
            #if DEBUG
                if debugCapture != nil {
                    recognizer.cancel()
                    return
                }
            #endif
            if recognizer.isPressed || recognizer.menuIsActive {
                recognizer.discardPendingInput()
            } else {
                // Drop stale commands without flashing the last valid gauge between live batches.
                recognizer.discardPendingInput()
                router.cancelTurn(preserveGauge: true)
            }
        }
        applicationObserver.didChange = { [weak self] application in
            guard let self else { return }
            #if DEBUG
                let capturing = debugCapture != nil || self.router.isTestingHUD
            #else
                let capturing = false
            #endif
            if !capturing, !self.router.keepsApplicationContext {
                recognizer.discardPendingInput()
            }
            self.router.applicationDidChange(to: application?.bundleIdentifier)
        }
    }

    static var doubleTapInterval: Duration {
        .milliseconds(Int(Defaults[.gestureDoubleClickIntervalMilliseconds].rounded()))
    }

    static func makeRecognizer(router: ActionRouter?) -> DialGestureRecognizer {
        let recognizer = DialGestureRecognizer()
        recognizer.repeatCommand = { [weak router] in router?.keepsMenuOpen == true }
        recognizer.menuActionCountProvider = { [weak router] in
            router?.actions.count ?? Defaults[.activeActionIDs].count
        }
        recognizer.menuSensitivityProvider = { Defaults[.dialMenuSensitivity] }
        recognizer.pressedModeProvider = { [weak router] followsTap in
            router?.pressedRotationMode(followsTap: followsTap) ?? .continuous
        }
        recognizer.configurationProvider = {
            .init(
                pressHoldDelay: .milliseconds(Int(Defaults[.gesturePressDelayMilliseconds].rounded())),
                doubleClickInterval: doubleTapInterval
            )
        }
        return recognizer
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        applicationObserver.start()
        router.applicationDidChange(to: applicationObserver.application?.bundleIdentifier)
        device.start()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeDevice() }
        }
    }

    private func resumeDevice() {
        guard isRunning else { return }
        #if DEBUG
            if device.useSimulator { return }
        #endif
        device.reconnect()
    }

    func beginOnboardingCapture(_ model: OnboardingModel) {
        recognizer.cancel()
        router.cancelTurn(preserveGauge: false)
        onboardingCapture = OnboardingInputCapture(model: model)
        device.setMenuActive(false)
    }

    func endOnboardingCapture() {
        guard onboardingCapture != nil else { return }
        onboardingCapture = nil
        recognizer.cancel()
        device.setMenuActive(false)
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        applicationObserver.stop()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        #if DEBUG
            endDebugCapture()
        #endif
        recognizer.cancel()
        device.stop()
    }

    #if DEBUG
        func setHUDTesting(_ enabled: Bool) {
            recognizer.cancel()
            router.setHUDTesting(enabled)
        }

        func beginDebugCapture(_ model: DialInputInspectorModel) {
            guard debugCapture == nil else { return }
            recognizer.cancel()
            debugCapture = model
            model.resetLiveInput = { [weak recognizer] in recognizer?.cancel() }
        }

        func endDebugCapture() {
            guard let model = debugCapture else { return }
            model.stop()
            model.resetLiveInput = nil
            debugCapture = nil
            recognizer.cancel()
        }
    #endif

    private func handle(_ gesture: DialInteraction) {
        #if DEBUG
            if let debugCapture {
                if !debugCapture.isReplaying { debugCapture.record(gesture) }
                return
            }
        #endif
        router.handle(gesture)
        // Only the live menu can retune hardware, never replay or the inspector.
        switch gesture {
        case .menuBegan: device.setMenuActive(router.menuIsPresented)
        case .menuCommitted, .menuDismissed, .cancelled: device.setMenuActive(router.menuIsPresented)
        default: break
        }
    }
}
