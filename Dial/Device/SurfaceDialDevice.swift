import Foundation
import Observation

nonisolated enum DialRotationFeedback: Equatable {
    case none
    case stepped
    case continuous
}

@MainActor
@Observable
final class SurfaceDialDevice {
    enum ConnectionState: Equatable {
        case stopped
        case discovering
        case connected(HIDDeviceManager.DeviceIdentity)
        case failed(HIDDeviceManager.HIDFailure)
    }

    static let shared = SurfaceDialDevice()

    private(set) var connectionState: ConnectionState = .stopped
    private(set) var lastReport: SurfaceDialReport?

    var onReport: (@MainActor (SurfaceDialReport) -> Void)?

    private let manager: HIDDeviceManager

    private init(manager: HIDDeviceManager = .init()) {
        self.manager = manager
        manager.eventHandler = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handle(event)
            }
        }
    }

    func start() {
        guard connectionState == .stopped else { return }
        connectionState = .discovering
        manager.start()
    }

    func stop() {
        manager.stop()
        connectionState = .stopped
    }

    func reconnect() {
        connectionState = .discovering
        manager.restart()
    }

    func playSteppedHaptic(repetitions: UInt8 = 1) {
        manager.playSteppedHaptic(repetitions: repetitions)
    }

    func playContinuousFeedback() {
        manager.playContinuousFeedback()
    }

    func configureRotationFeedback(_ feedback: DialRotationFeedback) {
        manager.configureRotationFeedback(feedback)
    }

    private func handle(_ event: HIDDeviceManager.Event) {
        switch event {
        case let .connected(identity):
            connectionState = .connected(identity)
        case .disconnected:
            if connectionState != .stopped {
                connectionState = .discovering
            }
        case let .report(report):
            lastReport = report
            onReport?(report)
        case let .failure(failure):
            connectionState = .failed(failure)
        }
    }
}
