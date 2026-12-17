#if DEBUG
    import CoreAudio
    import DialAdapterKit
    import Foundation

    @MainActor
    final class DialInputReplay {
        private let recognizer: DialGestureRecognizer
        /// Never publish replayed data as live input or open a second hardware connection.
        private let source: SurfaceDialDevice

        init(
            recognizer: DialGestureRecognizer,
            source: SurfaceDialDevice = .init(),
            onReport: @escaping @MainActor (SurfaceDialReport) -> Void,
            onGesture: @escaping (DialGesture) -> Void
        ) {
            self.recognizer = recognizer
            self.source = source
            source.onRawReport = onReport
            source.onReport = { [weak recognizer] in recognizer?.process($0) }
            recognizer.handler = onGesture
        }

        func play(_ trace: DialInputTrace) async throws {
            try trace.validate()
            let parser = SurfaceDialReportParser()
            let start = ContinuousClock.now
            let hostStart = AudioGetCurrentHostTime()
            do {
                for frame in trace.frames {
                    let deadline = start.advanced(by: .microseconds(frame.offsetUS))
                    try await Task.sleep(until: deadline, clock: .continuous)
                    try Task.checkCancellation()
                    let timestamp = hostStart + AudioConvertNanosToHostTime(frame.offsetUS * 1000)
                    try source.process(parser.parse(Data(frame.bytes), timestamp: timestamp))
                }
                await recognizer.finishReplay()
                try Task.checkCancellation()
            } catch {
                recognizer.cancel()
                throw error
            }
        }

        func cancel() {
            recognizer.cancel()
            recognizer.handler = nil
        }

        static func runCommand(_ argument: String) async {
            do {
                let trace = try DialInputTrace.Sample(rawValue: argument)?.trace
                    ?? DialInputTrace.load(URL(fileURLWithPath: argument))
                let recognizer = DialController.makeRecognizer(router: nil)
                recognizer.clickPolicyProvider = { .exclusiveDoubleClick }
                var gestures: [DialGesture] = []
                let replay = DialInputReplay(
                    recognizer: recognizer,
                    onReport: { _ in },
                    onGesture: { gestures.append($0) }
                )
                try await replay.play(trace)
                let output = try JSONEncoder().encode(gestures)
                FileHandle.standardOutput.write(output)
                FileHandle.standardOutput.write(Data([0x0A]))
                exit(EXIT_SUCCESS)
            } catch {
                FileHandle.standardError.write(Data("Dial: \(error.localizedDescription)\n".utf8))
                exit(EXIT_FAILURE)
            }
        }
    }
#endif
