import Defaults
import Foundation
import Observation

nonisolated enum DialRotationFeedback: Equatable {
    case none
    case stepped(stepsPerRotation: Int)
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
    #if DEBUG
        var onRawReport: (@MainActor (SurfaceDialReport) -> Void)?
    #endif

    private let manager: HIDDeviceManager
    @ObservationIgnored private let rotationIdleDelay: Duration
    @ObservationIgnored private var rotationIdleTask: Task<Void, Never>?
    @ObservationIgnored private var reportGeneration = 0
    @ObservationIgnored private let directionReversedProvider: @MainActor () -> Bool

    init(
        manager: HIDDeviceManager = .init(),
        rotationIdleDelay: Duration = .milliseconds(300),
        directionReversedProvider: @escaping @MainActor () -> Bool = {
            Defaults[.globalDirectionReversed]
        }
    ) {
        self.manager = manager
        self.rotationIdleDelay = rotationIdleDelay
        self.directionReversedProvider = directionReversedProvider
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

    func startContinuousFeedback() {
        manager.startContinuousFeedback()
    }

    func stopContinuousFeedback() {
        manager.stopContinuousFeedback()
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
            process(report)
        case let .failure(failure):
            connectionState = .failed(failure)
        }
    }

    func process(_ report: SurfaceDialReport) {
        #if DEBUG
            onRawReport?(report)
        #endif
        accept(report)
        onReport?(Self.routedReport(report, directionReversed: directionReversedProvider()))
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

    nonisolated static func routedReport(
        _ report: SurfaceDialReport,
        directionReversed: Bool
    ) -> SurfaceDialReport {
        guard directionReversed, report.rotationDelta != 0 else { return report }
        return SurfaceDialReport(
            buttonState: report.buttonState,
            rotationDelta: -report.rotationDelta,
            timestamp: report.timestamp,
            bytes: report.bytes
        )
    }

    private func cancelRotationIdleReset() {
        rotationIdleTask?.cancel()
        rotationIdleTask = nil
        reportGeneration &+= 1
    }
}
