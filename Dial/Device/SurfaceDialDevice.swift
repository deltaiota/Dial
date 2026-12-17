import Defaults
import Foundation
import Observation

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
    private(set) var physicalRotationDegrees = 0.0
    private(set) var latestPhysicalRotationDegrees = 0.0

    var onReport: (@MainActor (SurfaceDialReport) -> Void)?
    var onDisconnect: (@MainActor () -> Void)?
    #if DEBUG
        var onRawReport: (@MainActor (SurfaceDialReport) -> Void)?
        var useSimulator = false {
            didSet {
                guard useSimulator != oldValue else { return }
                connectionState = .discovering
                manager.useSimulator(at: useSimulator ? DialSimulatorIPC.endpoint : nil)
            }
        }
    #endif

    private let manager: HIDDeviceManager
    @ObservationIgnored private let directionReversedProvider: @MainActor () -> Bool

    init(
        manager: HIDDeviceManager = .init(),
        directionReversedProvider: @escaping @MainActor () -> Bool = {
            Defaults[.globalDirectionReversed]
        }
    ) {
        self.manager = manager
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
        lastReport = nil
        latestPhysicalRotationDegrees = 0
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

    private func handle(_ event: HIDDeviceManager.Event) {
        switch event {
        case let .connected(identity):
            connectionState = .connected(identity)
        #if DEBUG
            case .simulatorCancelled:
                lastReport = nil
                latestPhysicalRotationDegrees = 0
                onDisconnect?()
        #endif
        case .disconnected:
            lastReport = nil
            latestPhysicalRotationDegrees = 0
            if connectionState != .stopped {
                connectionState = .discovering
                onDisconnect?()
            }
        case let .report(report):
            process(report)
        case let .failure(failure):
            connectionState = .failed(failure)
        }
    }

    func process(_ report: SurfaceDialReport) {
        lastReport = report
        if report.rotationDelta != 0 {
            latestPhysicalRotationDegrees = Double(report.rotationDelta)
            physicalRotationDegrees += latestPhysicalRotationDegrees
        }
        #if DEBUG
            onRawReport?(report)
        #endif
        onReport?(Self.routedReport(report, directionReversed: directionReversedProvider()))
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
}
