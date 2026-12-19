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
            #if DEBUG
                if self?.debugCapture != nil { return }
            #endif
            self?.router.buttonChanged(pressed: pressed)
        }
        recognizer.handler = { [weak self] gesture in
            self?.handle(gesture)
        }
        #if DEBUG
            recognizer.clickPolicyProvider = { [weak self, weak router] in
                self?.debugCapture?.clickPolicy ?? router?.currentAction?.clickPolicy ?? .singleOnly
            }
            device.onRawReport = { [weak self] report in
                guard let model = self?.debugCapture, !model.isReplaying else { return }
                model.receiveLiveReport(report)
            }
        #endif
        device.onReport = { [weak self] report in
            #if DEBUG
                if self?.debugCapture?.isReplaying == true { return }
            #endif
            self?.recognizer.process(report)
        }
        device.onDisconnect = { [weak recognizer] in
            recognizer?.cancel()
        }
        device.onInputDelay = { [weak self] in
            guard let self else { return }
            #if DEBUG
                if debugCapture != nil {
                    recognizer.cancel()
                    return
                }
            #endif
            if recognizer.isPressed {
                recognizer.cancel()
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

    static func makeRecognizer(router: ActionRouter?) -> DialGestureRecognizer {
        let recognizer = DialGestureRecognizer()
        recognizer.menuActionCountProvider = { [weak router] in
            router?.actions.count ?? Defaults[.activeActionIDs].count
        }
        recognizer.menuSensitivityProvider = { Defaults[.dialMenuSensitivity] }
        recognizer.clickPolicyProvider = { [weak router] in router?.currentAction?.clickPolicy ?? .singleOnly }
        recognizer.configurationProvider = { [weak router] in
            .init(
                pressHoldDelay: .milliseconds(Int(Defaults[.gesturePressDelayMilliseconds].rounded())),
                menuHoldDelay: .milliseconds(Int(Defaults[.gestureMenuDelayMilliseconds].rounded())),
                doubleClickInterval: .milliseconds(
                    Int(Defaults[.gestureDoubleClickIntervalMilliseconds].rounded())
                ),
                rotationInputMode: router?.currentAction?.rotationInputMode(pressed: true) ?? .continuous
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

    func stop() {
        guard isRunning else { return }
        isRunning = false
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

    private func handle(_ gesture: DialGesture) {
        // Only the live recognizer reaches this point. Replaying a menu must not retune hardware.
        switch gesture {
        case .menuBegan where !router.actions.isEmpty: device.setMenuActive(true)
        case .menuCommitted, .cancelled: device.setMenuActive(false)
        default: break
        }
        #if DEBUG
            if let debugCapture {
                if !debugCapture.isReplaying { debugCapture.record(gesture) }
                return
            }
        #endif
        router.handle(gesture)
    }
}
