import AppKit
import Defaults
import Foundation

@MainActor
final class DialController {
    static let shared = DialController()

    let device: SurfaceDialDevice
    let router: ActionRouter
    let applicationObserver: FrontmostApplicationObserver

    private let recognizer: DialGestureRecognizer
    private var isRunning = false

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

        recognizer.handler = { [weak router] gesture in
            router?.handle(gesture)
        }
        recognizer.menuActionCountProvider = { [weak router] in
            router?.actions.count ?? 0
        }
        recognizer.menuSensitivityProvider = {
            Defaults[.dialMenuSensitivity]
        }
        recognizer.directionReversedProvider = {
            Defaults[.globalDirectionReversed]
        }
        device.onReport = { [weak recognizer] report in
            recognizer?.process(report)
        }
        applicationObserver.didChange = { [weak router] application in
            router?.applicationDidChange(to: application?.bundleIdentifier)
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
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
}
