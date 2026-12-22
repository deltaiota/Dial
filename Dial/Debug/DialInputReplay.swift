#if DEBUG
    import CoreAudio
    import DialAdapterKit
    import Foundation

    @MainActor
    final class DialInputReplay {
        private let recognizer: DialGestureRecognizer
        /// Never publish replayed data as live input or open a second hardware connection.
        private let source: SurfaceDialDevice
        private var didCancel = false

        init(
            recognizer: DialGestureRecognizer,
            source: SurfaceDialDevice = .init(),
            onReport: @escaping @MainActor (SurfaceDialReport) -> Void,
            onInteraction: @escaping (DialInteraction) -> Void
        ) {
            self.recognizer = recognizer
            self.source = source
            source.onRawReport = onReport
            source.onReport = { [weak recognizer] in recognizer?.process($0) }
            recognizer.handler = onInteraction
        }

        func play(_ trace: DialInputTrace) async throws {
            try trace.validate()
            didCancel = false
            let start = ContinuousClock.now
            let hostStart = AudioGetCurrentHostTime()
            do {
                for frame in trace.frames {
                    let deadline = start.advanced(by: .microseconds(frame.offsetUS))
                    try await Task.sleep(until: deadline, clock: .continuous)
                    try Task.checkCancellation()
                    let timestamp = hostStart + AudioConvertNanosToHostTime(frame.offsetUS * 1000)
                    try source.process(frame.report(timestamp: timestamp))
                }
                await recognizer.finishReplay()
                if recognizer.isPressed || recognizer.menuIsActive {
                    cancelRecognizer()
                }
                try Task.checkCancellation()
            } catch {
                cancelRecognizer()
                throw error
            }
        }

        func cancel() {
            cancelRecognizer()
            recognizer.handler = nil
        }

        private func cancelRecognizer() {
            guard !didCancel else { return }
            didCancel = true
            if recognizer.isPressed { recognizer.buttonChanged?(false) }
            recognizer.cancel()
        }

        static func runCommand(_ argument: String) async {
            do {
                let trace = try DialInputTrace.Sample(rawValue: argument)?.trace
                    ?? DialInputTrace.load(URL(fileURLWithPath: argument))
                let recognizer = DialController.makeRecognizer(router: nil)
                var interactions: [DialInteraction] = []
                let replay = DialInputReplay(
                    recognizer: recognizer,
                    onReport: { _ in },
                    onInteraction: { interactions.append($0) }
                )
                try await replay.play(trace)
                let output = try JSONEncoder().encode(interactions)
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
