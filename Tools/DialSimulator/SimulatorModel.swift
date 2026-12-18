import Foundation
import Observation

@MainActor
@Observable
final class SimulatorModel {
    private var connection: DialSimulatorIPC?
    private(set) var connected = false
    private(set) var pressed = false
    private var angleTenths = 0
    var angle: Double { Double(angleTenths) / 10 }
    private(set) var pulses = 0
    private(set) var continuous = false
    private(set) var pulsing = false
    private(set) var recording: DialInputTrace?
    private(set) var filename = ""
    private(set) var playback: Task<Void, Never>?
    var sample: DialInputTrace.Sample? = .pressTurn
    var error: String?
    private var fractionalTicks = 0.0
    @ObservationIgnored private var pulseEnd: Task<Void, Never>?
    @ObservationIgnored private var handshake: Task<Void, Never>?
    @ObservationIgnored private var logging = false

    var connecting: Bool { connection != nil && !connected }
    var canTurn: Bool { connected && playback == nil }

    func connect() {
        guard connection == nil else { return }
        error = nil
        do {
            let peer = try DialSimulatorIPC.connect()
            connection = peer
            peer.receive { [weak self] data in
                MainActor.assumeIsolated { self?.receive(data) }
            } closed: { [weak self] in
                MainActor.assumeIsolated { self?.lostConnection() }
            }
            handshake = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { self?.connection?.close() }
            }
        } catch {
            self.error = String(localized: "Enable Use Dial Simulator in Dial’s About settings (Debug).")
        }
    }

    func disconnect() {
        let peer = connection
        connection = nil
        peer?.close()
    }

    private func lostConnection() {
        if connection != nil {
            error = connected ? String(localized: "Dial disconnected.")
                : String(localized: "Dial is busy or unavailable.")
        }
        handshake?.cancel()
        playback?.cancel()
        playback = nil
        pulseEnd?.cancel()
        connection = nil
        connected = false
        continuous = false
        pulsing = false
        pressed = false
        fractionalTicks = 0
    }

    private func receive(_ data: Data) {
        if !connected {
            guard data == Data(HapticPlayback.configuration) else {
                connection?.close()
                return
            }
            if logging { print("feature \(Array(data))") }
            handshake?.cancel()
            angleTenths = 0
            pulses = 0
            connected = true
            return
        }
        guard let mode = HapticPlayback.Command(report: data) else {
            connection?.close()
            return
        }
        if logging { print("output \(Array(data))") }
        switch mode {
        case let .click(repetitions):
            continuous = false
            let count = Int(repetitions)
            pulses += count
            pulsing = true
            pulseEnd?.cancel()
            pulseEnd = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(45 * count))
                if !Task.isCancelled { self?.pulsing = false }
            }
        case .continuous: continuous = true
        case .stop: continuous = false
        }
    }

    func turn(_ degrees: Double) {
        guard canTurn else { return }
        fractionalTicks += min(Double(Int16.max), max(Double(Int16.min), degrees * 10))
        let ticks = Int(Int16(clamping: Int(fractionalTicks.rounded())))
        guard ticks != 0 else { return }
        fractionalTicks -= Double(ticks)
        transmit(pressed: pressed, tenths: ticks)
    }

    func press(_ down: Bool) {
        guard canTurn, pressed != down else { return }
        fractionalTicks = 0
        transmit(pressed: down, tenths: 0)
    }

    private func transmit(pressed: Bool, tenths: Int) {
        let data = Data([1, pressed ? 1 : 0, UInt8(truncatingIfNeeded: tenths), UInt8(truncatingIfNeeded: tenths >> 8)])
        guard connection?.send(data) == true else { return }
        self.pressed = pressed
        angleTenths += tenths
        if logging { print("input \(Array(data))") }
    }

    func load(_ url: URL) {
        do {
            recording = try .load(url)
            filename = url.lastPathComponent
            sample = nil
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func play() {
        guard canTurn, !pressed, let trace = sample?.trace ?? recording else { return }
        playback = Task {
            do {
                try await stream(trace)
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
            }
            playback = nil
        }
    }

    func stop() {
        playback?.cancel()
        playback = nil
        // Cancelling a hold must not synthesize a release that commits a click or menu selection.
        pressed = false
        connection?.send(DialSimulatorIPC.cancelInput)
    }

    func runCommand(_ trace: DialInputTrace) async throws {
        logging = true
        connect()
        defer { disconnect() }
        await handshake?.value
        guard connected else { throw SimulatorError(error ?? "Dial unavailable") }
        try await stream(trace)
        try await Task.sleep(for: .seconds(1))
        guard connected else { throw SimulatorError("Dial disconnected") }
    }

    private func stream(_ trace: DialInputTrace) async throws {
        fractionalTicks = 0
        let start = SuspendingClock.now
        for frame in trace.frames {
            try await Task.sleep(until: start.advanced(by: .microseconds(frame.offsetUS)), clock: .suspending)
            try Task.checkCancellation()
            let report = try frame.report()
            guard Int16(exactly: report.rotationTenths) != nil else { throw DialInputTrace.Failure.invalidTrace }
            transmit(pressed: report.buttonState == .pressed, tenths: report.rotationTenths)
            guard connected else { throw SimulatorError("Dial disconnected") }
        }
    }
}
