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
    @ObservationIgnored private var menuActive = false
    @ObservationIgnored private var awaitingSessionBoundary: UInt64?
    #if DEBUG
        var onRawReport: (@MainActor (SurfaceDialReport) -> Void)?
        var useSimulator: Bool {
            get { simulatorEndpoint != nil }
            set { simulatorEndpoint = newValue ? DialSimulatorIPC.endpoint : nil }
        }

        var simulatorEndpoint: URL? {
            didSet {
                guard simulatorEndpoint != oldValue else { return }
                manager.setSimulatorEndpoint(simulatorEndpoint)
                if connectionState != .stopped { reconnect() }
            }
        }
    #endif

    private let manager: HIDDeviceManager
    @ObservationIgnored private var detentFeedback = DetentFeedback()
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
        awaitingSessionBoundary = manager.start()
    }

    func stop() {
        manager.stop()
        connectionState = .stopped
        resetTransientInputState()
    }

    func reconnect() {
        let previous = connectionState
        connectionState = .discovering
        resetTransientInputState()
        if case .connected = previous { onDisconnect?() }
        awaitingSessionBoundary = manager.restart()
    }

    func setMenuActive(_ active: Bool) {
        menuActive = active
        manager.setMenuActive(active)
    }

    func playDetent(steps: Int) {
        if detentFeedback.shouldPulse(steps: steps, at: .now) { playSteppedHaptic() }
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
        guard connectionState != .stopped else { return }
        if let expected = awaitingSessionBoundary {
            guard case .sessionBegan(expected) = event else { return }
            awaitingSessionBoundary = nil
        }
        switch event {
        case .sessionBegan: break
        case let .connected(identity):
            connectionState = .connected(identity)
            // The manager drops menu changes while no device is attached. Restore the live
            // presentation state after every initial connection and reconnect.
            manager.setMenuActive(menuActive)
        #if DEBUG
            case .simulatorCancelled:
                resetTransientInputState()
                onDisconnect?()
        #endif
        case .disconnected:
            guard case .connected = connectionState else { return }
            resetTransientInputState()
            connectionState = .discovering
            onDisconnect?()
        case let .report(report):
            // Configuration completes before `connected`. Input queued by a prior connection
            // must not leak into a stopped or reconnecting session.
            guard case .connected = connectionState else { return }
            process(report, receivedAt: mach_absolute_time())
        case let .failure(failure):
            resetTransientInputState()
            connectionState = .failed(failure)
            onDisconnect?()
        }
    }

    private func resetTransientInputState() {
        lastReport = nil
        latestPhysicalRotationDegrees = 0
        droppingBacklog = false
        detentFeedback = DetentFeedback()
        rotationIdleTask?.cancel()
        rotationIdleTask = nil
        rotationDeadline = .now
    }

    func process(_ report: SurfaceDialReport, receivedAt: UInt64? = nil) {
        lastReport = report
        if report.rotationDelta != 0 {
            latestPhysicalRotationDegrees = report.rotationDegrees
            physicalRotationTenths += report.rotationTenths
            rotationDeadline = .now + .milliseconds(160)
            if rotationIdleTask == nil {
                rotationIdleTask = Task { [weak self] in
                    while !Task.isCancelled, let deadline = self?.rotationDeadline, deadline > .now {
                        do {
                            try await Task.sleep(until: deadline, clock: .continuous)
                        } catch {
                            return
                        }
                    }
                    guard !Task.isCancelled else { return }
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
