#if DEBUG
    import CoreAudio
    @testable import Dial
    import DialAdapterKit
    import Foundation
    import Testing

    @MainActor
    struct DialInputReplayTests {
        @Test func roundTripPreservesRawInputTimingBeyondVisibleHistory() throws {
            let model = DialInputInspectorModel()
            model.startRecording()
            for index in 0 ... 5005 {
                let time = AudioConvertNanosToHostTime(UInt64(index + 1000) * 1_000_000)
                try model.receiveLiveReport(SurfaceDialReportParser().parse(Data([1, 0, 255, 255]), timestamp: time))
            }
            model.stop()
            #expect(model.rawReports.count == 5000)
            model.clear()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            try model.selectedTrace.save(url)
            let saved = try DialInputTrace.load(url)
            #expect(saved.frames.count == 5006)
            #expect(saved.frames.first?.offsetUS == 0)
            #expect(saved.frames.last?.offsetUS == 5_005_000)
            #expect(saved.frames.last?.bytes == [1, 0, 255, 255])
        }

        @Test func recordingInterruptedDuringHoldKeepsOnlyCompleteInput() throws {
            let model = DialInputInspectorModel()
            model.startRecording()
            let parser = SurfaceDialReportParser()
            try model.receiveLiveReport(parser.parse(Data([1, 0, 8, 0]), timestamp: 10))
            try model.receiveLiveReport(parser.parse(Data([1, 1, 0, 0]), timestamp: 20))
            try model.receiveLiveReport(parser.parse(Data([1, 1, 45, 0]), timestamp: 30))
            model.record(.cancelled)
            #expect(!model.isBusy)
            #expect(model.errorMessage != nil)
            #expect(model.selectedTrace.frames.map(\.bytes) == [[1, 0, 8, 0]])
        }

        @Test func rejectsInvalidSequenceBeforeDispatch() async {
            var reports: [SurfaceDialReport] = []
            let player = DialInputReplay(recognizer: .init(), onReport: { reports.append($0) }, onGesture: { _ in })
            let first = DialInputTrace.Frame(offsetUS: 0, bytes: [1, 0, 8, 0])
            let second = DialInputTrace.Frame(offsetUS: 500, bytes: [1, 0, 0, 0])
            let invalid: [DialInputTrace.Frame] = [
                .init(offsetUS: 499, bytes: [1, 0, 9, 0]),
                .init(offsetUS: 500, bytes: [1, 1, 0, 0]),
                .init(offsetUS: 500, bytes: [2, 0, 0, 0]),
                .init(offsetUS: 500, bytes: [1, 0]),
                .init(offsetUS: UInt64.max, bytes: [1, 0, 0, 0])
            ]
            for frame in invalid {
                await #expect(throws: DialInputTrace.Failure.self) {
                    try await player.play(.init(frames: [first, second, frame]))
                }
            }
            #expect(reports.isEmpty)
        }

        @Test func reversedReplayPreservesSignedBytesAndDrainsSmallFinalTurn() async throws {
            var raw: [SurfaceDialReport] = []
            var output: [DialGesture] = []
            let player = DialInputReplay(
                recognizer: .init(),
                source: .init(directionReversedProvider: { true }),
                onReport: { raw.append($0) },
                onGesture: { output.append($0) }
            )
            try await player.play(.init(frames: [.init(offsetUS: 0, bytes: [1, 0, 254, 255])]))
            #expect(raw.first?.rotationDelta == -2)
            #expect(output == [.rotation(delta: 2, velocity: 0)])
        }

        @Test func nativeRecordingReplaysFractionalInputWithoutChangingActionSensitivity() async throws {
            var trace = DialInputTrace()
            let parser = SurfaceDialReportParser(resolution: .tenths)
            for ticks: UInt8 in [3, 4, 3] {
                try trace.append(parser.parse(Data([1, 0, ticks, 0]), timestamp: 1), since: 1)
            }
            let saved = try JSONDecoder().decode(DialInputTrace.self, from: JSONEncoder().encode(trace))
            var raw: [Double] = []
            var output: [DialGesture] = []
            let source = SurfaceDialDevice(directionReversedProvider: { true })
            let player = DialInputReplay(recognizer: .init(), source: source, onReport: { raw.append($0.rotationDegrees) }, onGesture: { output.append($0) })
            try await player.play(saved)
            #expect(raw == [0.3, 0.4, 0.3])
            #expect(source.physicalRotationDegrees == 1)
            #expect(output == [.rotation(delta: -1, velocity: 0)])
        }

        @Test func exclusiveClickIsNotLostAfterLastFrame() async throws {
            let recognizer = DialGestureRecognizer(configuration: .init(doubleClickInterval: .milliseconds(50)))
            recognizer.clickPolicyProvider = { .exclusiveDoubleClick }
            var output: [DialGesture] = []
            let player = DialInputReplay(recognizer: recognizer, onReport: { _ in }, onGesture: { output.append($0) })
            try await player.play(.init(frames: [
                .init(offsetUS: 0, bytes: [1, 1, 0, 0]), .init(offsetUS: 1000, bytes: [1, 0, 0, 0])
            ]))
            #expect(output == [.clickPending, .click])
        }

        @Test func cancellationDuringPressedTurnReleasesWithoutCommitting() async {
            let recognizer = DialGestureRecognizer()
            let (signal, continuation) = AsyncStream<Void>.makeStream()
            var output: [DialGesture] = []
            let player = DialInputReplay(
                recognizer: recognizer,
                onReport: { _ in },
                onGesture: { gesture in
                    output.append(gesture)
                    if case .pressRotation = gesture { continuation.yield() }
                }
            )
            let task = Task {
                defer { continuation.finish() }
                try await player.play(.init(frames: [
                    .init(offsetUS: 0, bytes: [1, 1, 45, 0]), .init(offsetUS: 1_000_000, bytes: [1, 0, 0, 0])
                ]))
            }
            for await _ in signal {
                task.cancel()
                player.cancel()
                break
            }
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(output.suffix(2) == [.pressingChanged(isPressed: false, followsClick: false), .cancelled])
            #expect(!recognizer.isPressed)
            #expect(!output.contains(.click))
        }

        @Test func menuHoldUsesTheProductionSelectionThreshold() async throws {
            let recognizer = DialGestureRecognizer(configuration: .init(
                pressHoldDelay: .milliseconds(5), menuHoldDelay: .milliseconds(15)
            ))
            recognizer.menuActionCountProvider = { 4 }
            recognizer.menuSensitivityProvider = { 2 }
            var output: [DialGesture] = []
            let player = DialInputReplay(
                recognizer: recognizer,
                source: .init(directionReversedProvider: { false }),
                onReport: { _ in },
                onGesture: { output.append($0) }
            )
            try await player.play(.init(frames: [
                .init(offsetUS: 0, bytes: [1, 1, 0, 0]),
                .init(offsetUS: 100_000, bytes: [1, 1, 45, 0]),
                .init(offsetUS: 110_000, bytes: [1, 0, 0, 0])
            ]))
            #expect(output.suffix(3) == [.menuBegan, .menuChanged(delta: 1), .menuCommitted])
        }

        @Test func menuRetainsPartialDetentsAcrossResolutionChangesAndReversal() async throws {
            let recognizer = DialGestureRecognizer(configuration: .init(
                pressHoldDelay: .milliseconds(5), menuHoldDelay: .milliseconds(15)
            ))
            recognizer.menuActionCountProvider = { 8 }
            recognizer.menuSensitivityProvider = { 1 }
            let source = SurfaceDialDevice(directionReversedProvider: { false })
            var steps: [Int] = []
            let player = DialInputReplay(recognizer: recognizer, source: source, onReport: { _ in }) { gesture in
                if case let .menuChanged(delta) = gesture { steps.append(delta) }
            }
            // 43° + 2° crosses the first slot. Reverse 44° + 1° to land back at the origin.
            try await player.play(.init(frames: [
                .init(offsetUS: 0, bytes: [1, 1, 0, 0], unitsPerTurn: .degrees),
                .init(offsetUS: 100_000, bytes: [1, 1, 43, 0], unitsPerTurn: .degrees),
                .init(offsetUS: 110_000, bytes: [1, 1, 1, 0], unitsPerTurn: .twoDegrees),
                .init(offsetUS: 120_000, bytes: [1, 1, 234, 255], unitsPerTurn: .twoDegrees),
                .init(offsetUS: 130_000, bytes: [1, 1, 255, 255], unitsPerTurn: .degrees),
                .init(offsetUS: 140_000, bytes: [1, 0, 0, 0], unitsPerTurn: .degrees)
            ]))
            #expect(steps == [1, -1])
            #expect(source.physicalRotationDegrees == 0)
        }

        @Test func inspectorIgnoresLiveInputWhileReplayingAndRestoresItOnStop() throws {
            let model = DialInputInspectorModel()
            let live = try SurfaceDialReportParser().parse(Data([1, 0, 99, 0]))
            model.play()
            model.receiveLiveReport(live)
            #expect(model.rawReports.isEmpty)
            model.stop()
            model.receiveLiveReport(live)
            #expect(model.rawReports.map(\.rotationDelta) == [99])
            #expect(!model.isBusy)
        }
    }
#endif
