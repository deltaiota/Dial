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
    private var physicalRotationTenths = 0
    var physicalRotationDegrees: Double { Double(physicalRotationTenths) / 10 }
    private(set) var latestPhysicalRotationDegrees = 0.0

    var onReport: (@MainActor (SurfaceDialReport) -> Void)?
    var onDisconnect: (@MainActor () -> Void)?
    var onInputDelay: (@MainActor () -> Void)?
    @ObservationIgnored private var droppingBacklog = false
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
    @ObservationIgnored private var rotationIdleTask: Task<Void, Never>?
    @ObservationIgnored private var rotationDeadline = ContinuousClock.now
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
            // Preserve the HID queue's ordering across button, removal and reconnect events.
            DispatchQueue.main.async { [weak self] in self?.handle(event) }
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

    func setMenuActive(_ active: Bool) {
        manager.setMenuActive(active)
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
            process(report, receivedAt: mach_absolute_time())
        case let .failure(failure):
            lastReport = nil
            latestPhysicalRotationDegrees = 0
            connectionState = .failed(failure)
            onDisconnect?()
        }
    }

    func process(_ report: SurfaceDialReport, receivedAt: UInt64? = nil) {
        lastReport = report
        if report.rotationDelta != 0 {
            latestPhysicalRotationDegrees = report.rotationDegrees
            physicalRotationTenths += report.rotationTenths
            rotationDeadline = .now + .milliseconds(160)
            if rotationIdleTask == nil {
                rotationIdleTask = Task { [weak self] in
                    while let deadline = self?.rotationDeadline, deadline > .now {
                        try? await Task.sleep(until: deadline, clock: .continuous)
                    }
                    self?.latestPhysicalRotationDegrees = 0
                    self?.rotationIdleTask = nil
                }
            }
        }
        #if DEBUG
            onRawReport?(report)
        #endif
        if let receivedAt, report.isDelayed(at: receivedAt) {
            if !droppingBacklog { onInputDelay?() }
            droppingBacklog = true
            return
        }
        droppingBacklog = false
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
            bytes: report.bytes,
            resolution: report.resolution
        )
    }
}
