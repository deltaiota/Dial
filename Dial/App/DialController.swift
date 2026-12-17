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
    #if DEBUG
        private struct DebugCapture {
            let reportHandler: (SurfaceDialReport) -> Void
            let gestureHandler: (DialGesture) -> Void
            let clickPolicy: () -> DialClickPolicy
        }

        private var debugCapture: DebugCapture?
    #endif

    private init(
        device: SurfaceDialDevice = .shared,
        router: ActionRouter = .shared,
        applicationObserver: FrontmostApplicationObserver = .init(),
        recognizer: DialGestureRecognizer = .init()
    ) {
        self.device = device
        self.router = router
        self.applicationObserver = applicationObserver
        self.recognizer = recognizer

        recognizer.handler = { [weak self] gesture in
            self?.handle(gesture)
        }
        recognizer.menuActionCountProvider = { [weak router] in
            router?.actions.count ?? 0
        }
        recognizer.menuSensitivityProvider = {
            Defaults[.dialMenuSensitivity]
        }
        recognizer.clickPolicyProvider = { [weak self, weak router] in
            #if DEBUG
                if let capture = self?.debugCapture {
                    return capture.clickPolicy()
                }
            #endif
            return router?.currentAction?.clickPolicy ?? .singleOnly
        }
        recognizer.configurationProvider = { [weak router] in
            .init(
                pressHoldDelay: .milliseconds(Int(Defaults[.gesturePressDelayMilliseconds].rounded())),
                menuHoldDelay: .milliseconds(Int(Defaults[.gestureMenuDelayMilliseconds].rounded())),
                doubleClickInterval: .milliseconds(
                    Int(Defaults[.gestureDoubleClickIntervalMilliseconds].rounded())
                ),
                rotationInputMode: router?.currentAction?.rotationInputMode ?? .continuous
            )
        }
        device.onReport = { [weak recognizer] report in
            recognizer?.process(report)
        }
        device.onDisconnect = { [weak recognizer] in
            recognizer?.cancel()
        }
        applicationObserver.didChange = { [weak router] application in
            router?.applicationDidChange(to: application?.bundleIdentifier)
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        #if DEBUG
            device.onRawReport = { [weak self] report in
                self?.debugCapture?.reportHandler(report)
            }
        #endif
        applicationObserver.start()
        router.applicationDidChange(to: applicationObserver.application?.bundleIdentifier)
        device.start()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        recognizer.cancel()
        device.stop()
    }

    #if DEBUG
        func beginDebugCapture(
            reportHandler: @escaping (SurfaceDialReport) -> Void,
            gestureHandler: @escaping (DialGesture) -> Void,
            clickPolicy: @escaping () -> DialClickPolicy
        ) {
            guard debugCapture == nil else { return }
            recognizer.cancel()
            debugCapture = .init(
                reportHandler: reportHandler,
                gestureHandler: gestureHandler,
                clickPolicy: clickPolicy
            )
        }

        func endDebugCapture() {
            guard debugCapture != nil else { return }
            debugCapture = nil
            recognizer.cancel()
        }
    #endif

    private func handle(_ gesture: DialGesture) {
        #if DEBUG
            if let debugCapture {
                debugCapture.gestureHandler(gesture)
                return
            }
        #endif
        router.handle(gesture)
    }
}
