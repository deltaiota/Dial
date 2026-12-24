import Foundation

@main
struct Simulator {
    private static let usage = """
    Usage: DialSimulator [descriptor]
           DialSimulator (ipc|inspect|analyze|send|verify) (turn|pressTurn|previousAction|menu|recording.json)
    """

    @MainActor
    static func main() async {
        do {
            let arguments = CommandLine.arguments
            if arguments.count == 1 || arguments[1].hasPrefix("-") {
                SimulatorPanel.runApplication()
                return
            }
            if arguments.count == 2, arguments[1] == "descriptor" {
                FileHandle.standardOutput.write(VirtualDial.descriptor)
                return
            }
            guard arguments.count == 3, ["ipc", "inspect", "analyze", "send", "verify"].contains(arguments[1]) else {
                throw SimulatorError(usage)
            }
            let input = arguments[2]
            let trace = try DialInputTrace.Sample(rawValue: input)?.trace
                ?? DialInputTrace.load(URL(fileURLWithPath: input))
            try trace.validate()
            if arguments[1] == "analyze" {
                try analyze(trace)
                return
            }
            if arguments[1] == "inspect" {
                for frame in trace.frames {
                    let packet = try frame.simulatorPacket()
                    print("\(frame.offsetUS) us input \(Array(packet)) touch=\(packet[1] & 2 != 0)")
                }
                return
            }
            if arguments[1] == "ipc" {
                try await SimulatorModel().runCommand(trace)
                return
            }
            try VirtualDial.ensureNoOtherDial()
            let session = Session(verify: arguments[1] == "verify")
            try await session.run(trace)
        } catch {
            FileHandle.standardError.write(Data("dial-sim: \(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func analyze(_ trace: DialInputTrace) throws {
        let start = ContinuousClock.now
        var sample = HIDMotionSample()
        var time = start
        func finish(_ reason: String) {
            guard !sample.isEmpty else { return }
            print("end=\(reason) \(sample.summary(at: time, live: false))")
            sample = HIDMotionSample()
        }
        for frame in trace.frames {
            time = start + .microseconds(frame.offsetUS)
            let report = try frame.report()
            if let reason = sample.boundary(before: report, at: time) { finish(reason) }
            sample.record(report, at: time)
            if sample.touchEnded { finish("touch-cleared") }
        }
        finish("recording")
    }

    static func packet(_ frame: DialInputTrace.Frame) throws -> Data {
        // CoreHID's virtual descriptor only declares the button and encoder, unlike physical IPC traces.
        let packet = try frame.simulatorPacket()
        return Data([1, packet[1] & 1, packet[2], packet[3]])
    }
}

private final class Session {
    private let host: HIDDeviceManager?
    private let delegate: VirtualDial
    private let continuation: AsyncStream<VirtualDial.Event>.Continuation
    private var iterator: AsyncStream<VirtualDial.Event>.Iterator

    init(verify: Bool) {
        let (stream, continuation) = AsyncStream<VirtualDial.Event>.makeStream()
        self.continuation = continuation
        self.iterator = stream.makeAsyncIterator()
        self.delegate = VirtualDial(events: continuation)
        self.host = verify ? HIDDeviceManager() : nil
        host?.eventHandler = { continuation.yield(.host($0)) }
    }

    func run(_ trace: DialInputTrace) async throws {
        guard let last = trace.frames.last else { throw DialInputTrace.Failure.invalidTrace }
        let timeout = Task { [continuation] in
            try await Task.sleep(for: .microseconds(last.offsetUS) + .seconds(10))
            continuation.finish()
        }
        defer {
            timeout.cancel()
            host?.stop()
            continuation.finish()
        }
        try await play(trace)
        if host != nil {
            guard case .host(.disconnected) = try await nextEvent() else {
                throw SimulatorError("Expected removal after dropping the virtual device")
            }
            print("Verified connection, \(trace.frames.count) reports, haptics and removal")
        }
    }

    private func play(_ trace: DialInputTrace) async throws {
        let device = try await VirtualDial.connect(delegate: delegate)
        host?.start()
        guard case .configured = try await nextEvent() else {
            throw SimulatorError("Expected the Dial configuration report")
        }
        if let host {
            guard case let .host(.connected(identity)) = try await nextEvent(),
                  identity.serialNumber == VirtualDial.serial
            else { throw SimulatorError("Unexpected connected device") }
            host.playSteppedHaptic()
            try await expectOutput(.click(1))
            host.startContinuousFeedback()
            try await expectOutput(.continuous)
            host.stopContinuousFeedback()
            try await expectOutput(.stop)
        }
        let start = SuspendingClock.now
        for frame in trace.frames {
            let packet = try Simulator.packet(frame)
            try await Task.sleep(until: start.advanced(by: .microseconds(frame.offsetUS)), clock: .suspending)
            try await delegate.send(packet, to: device)
            if host != nil {
                guard case let .host(.report(received)) = try await nextEvent(), received.bytes == packet else {
                    throw SimulatorError("Input mismatch at \(frame.offsetUS) µs")
                }
            }
        }
        if host == nil {
            // Let the app resolve deferred clicks and send feedback before device removal cancels the gesture.
            try await Task.sleep(for: .seconds(1))
            withExtendedLifetime(device) {}
        }
    }

    private func expectOutput(_ mode: HapticPlayback.Command) async throws {
        let expected = Data(mode.bytes)
        guard case let .output(bytes) = try await nextEvent(), bytes == expected else {
            throw SimulatorError("Expected \(mode) haptic report")
        }
    }

    private func nextEvent() async throws -> VirtualDial.Event {
        guard let event = await iterator.next() else {
            throw SimulatorError("HID timeout. For send, start Dial. For verify, quit Dial first.")
        }
        if case let .host(.failure(failure)) = event {
            throw SimulatorError("\(failure.operation): IOKit \(failure.code)")
        }
        return event
    }
}
