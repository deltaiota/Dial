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
    private(set) var rawRotationDegrees = 0
    private(set) var displayedRotationDelta = 0

    var onReport: (@MainActor (SurfaceDialReport) -> Void)?

    private let manager: HIDDeviceManager
    @ObservationIgnored private let rotationIdleDelay: Duration
    @ObservationIgnored private var rotationIdleTask: Task<Void, Never>?
    @ObservationIgnored private var reportGeneration = 0

    init(
        manager: HIDDeviceManager = .init(),
        rotationIdleDelay: Duration = .milliseconds(300)
    ) {
        self.manager = manager
        self.rotationIdleDelay = rotationIdleDelay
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
        cancelRotationIdleReset()
        displayedRotationDelta = 0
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
            cancelRotationIdleReset()
            displayedRotationDelta = 0
            if connectionState != .stopped {
                connectionState = .discovering
            }
        case let .report(report):
            accept(report)
            onReport?(report)
        case let .failure(failure):
            connectionState = .failed(failure)
        }
    }

    func accept(_ report: SurfaceDialReport) {
        lastReport = report
        rawRotationDegrees += report.rotationDelta

        guard report.rotationDelta != 0 else { return }

        cancelRotationIdleReset()
        displayedRotationDelta = report.rotationDelta
        reportGeneration &+= 1
        let generation = reportGeneration
        rotationIdleTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: rotationIdleDelay)
            } catch {
                return
            }
            guard !Task.isCancelled,
                  generation == reportGeneration
            else { return }
            displayedRotationDelta = 0
            rotationIdleTask = nil
        }
    }

    private func cancelRotationIdleReset() {
        rotationIdleTask?.cancel()
        rotationIdleTask = nil
        reportGeneration &+= 1
    }
}
