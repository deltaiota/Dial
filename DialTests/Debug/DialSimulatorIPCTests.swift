#if DEBUG
    @testable import Dial
    import Foundation
    import Testing

    @MainActor
    struct DialSimulatorIPCTests {
        private func waitFor(_ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !condition(), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            try #require(condition())
        }

        @Test func simulatorUsesPhysicalParserAndRealHapticGate() async throws {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("dial-\(UUID().uuidString.prefix(10))")
            let manager = HIDDeviceManager()
            let device = SurfaceDialDevice(manager: manager, directionReversedProvider: { true })
            let recognizer = DialGestureRecognizer()
            var interactions: [DialInteraction] = []
            var deltas: [Double] = []
            recognizer.handler = { interactions.append($0) }
            device.onReport = { deltas.append($0.rotationDegrees); recognizer.process($0) }
            device.onDisconnect = { recognizer.cancel() }
            manager.useSimulator(at: url)
            defer { device.stop() }
            try await waitFor { FileManager.default.fileExists(atPath: url.path) }
            let peer = try DialSimulatorIPC.connect(to: url)
            var feedback: [Data] = []
            var closed = false
            peer.receive(packet: { feedback.append($0) }, closed: { closed = true })
            try await waitFor { !feedback.isEmpty }
            #expect(feedback == [Data([1, 16, 14, 0, 0, 5, 80, 0])])
            for packet in [[1, 1, 0, 0], [1, 1, 62, 254], [1, 1, 132, 3]] as [[UInt8]] {
                #expect(peer.send(Data(packet)))
            }
            try await waitFor { deltas.count == 3 }
            #expect(deltas == [0, 45, -90])
            #expect(device.physicalRotationDegrees == 45)
            #expect(recognizer.isPressed)
            device.playSteppedHaptic(repetitions: 2)
            device.playSteppedHaptic()
            device.startContinuousFeedback()
            device.startContinuousFeedback()
            #expect(peer.send(DialSimulatorIPC.cancelInput))
            try await waitFor { feedback.count >= 4 && !recognizer.isPressed }
            #expect(feedback.dropFirst() == [Data([1, 1, 3, 0, 0]), Data([1, 0, 4, 0, 0]), Data([1, 0, 2, 0, 0])])
            #expect(interactions.suffix(2) == [.pressingChanged(isPressed: false, followsClick: false), .cancelled])
            #expect(!interactions.contains(.menuCommitted))
            #expect(!closed)
            #expect(peer.send(Data([1, 1, 0, 0])))
            try await waitFor { recognizer.isPressed }
            peer.close()
            try await waitFor { device.connectionState == .discovering && !recognizer.isPressed }
            #expect(device.lastReport == nil)
            #expect(interactions.last == .cancelled)
            device.stop()
            try await waitFor { !FileManager.default.fileExists(atPath: url.path) }
        }

        @Test func simulatorDoubleTapOpensMenuAndConfirmsReleasedSelection() async throws {
            let socket = FileManager.default.temporaryDirectory
                .appendingPathComponent("dial-\(UUID().uuidString.prefix(10))")
            let manager = HIDDeviceManager()
            let device = SurfaceDialDevice(manager: manager, directionReversedProvider: { false })
            let recognizer = DialGestureRecognizer(configuration: .init(doubleClickInterval: .milliseconds(100)))
            recognizer.menuActionCountProvider = { 8 }
            recognizer.menuSensitivityProvider = { 1 }
            var interactions: [DialInteraction] = []
            recognizer.handler = { interactions.append($0) }
            device.onReport = { recognizer.process($0) }
            device.onDisconnect = { recognizer.cancel() }
            manager.useSimulator(at: socket)
            defer { device.stop() }
            try await waitFor { FileManager.default.fileExists(atPath: socket.path) }
            let peer = try DialSimulatorIPC.connect(to: socket)
            defer { peer.close() }
            var ready = false
            peer.receive(packet: { _ in ready = true }, closed: {})
            try await waitFor { ready }

            for packet in [[1, 1, 0, 0], [1, 0, 0, 0], [1, 1, 0, 0], [1, 0, 0, 0]] as [[UInt8]] {
                #expect(peer.send(Data(packet)))
            }
            try await waitFor { interactions.contains(.menuBegan) }
            #expect(interactions.prefix(3) == [.switchAction, .restoreAction, .menuBegan])
            #expect(peer.send(Data([1, 0, 194, 1])))
            try await waitFor { interactions.contains(.menuChanged(delta: 1)) }
            #expect(peer.send(Data([1, 1, 0, 0])))
            #expect(peer.send(Data([1, 0, 0, 0])))
            try await waitFor { interactions.last == .menuCommitted }
            #expect(interactions.suffix(3) == [.menuChanged(delta: 1), .menuConfirmPending, .menuCommitted])
            #expect(!recognizer.isPressed)
        }

        @Test func physicalTracePreservesTouchWithoutCreatingAClick() async throws {
            let socket = FileManager.default.temporaryDirectory.appendingPathComponent("dial-\(UUID().uuidString.prefix(10))")
            let manager = HIDDeviceManager()
            let device = SurfaceDialDevice(manager: manager, directionReversedProvider: { false })
            var frames: [SurfaceDialReport] = []
            device.onReport = { frames.append($0) }
            manager.useSimulator(at: socket)
            defer { device.stop() }
            try await waitFor { FileManager.default.fileExists(atPath: socket.path) }
            let peer = try DialSimulatorIPC.connect(to: socket)
            defer { peer.close() }
            var ready = false
            peer.receive(packet: { _ in ready = true }, closed: {})
            try await waitFor { ready }
            let raw = DialInputTrace.Frame(offsetUS: 0, bytes: [1, 2, 0xFE, 0xFF, 10, 11, 12, 13, 58], unitsPerTurn: .tenths)
            let legacy = DialInputTrace.Frame(offsetUS: 10, bytes: [1, 2, 1, 0, 10, 11, 12, 13, 58])
            #expect(try peer.send(raw.simulatorPacket()))
            #expect(try peer.send(legacy.simulatorPacket()))
            let coarse = DialInputTrace.Frame(offsetUS: 20, bytes: raw.bytes, unitsPerTurn: .threeDegrees)
            #expect(try peer.send(coarse.simulatorPacket()))
            #expect(peer.send(Data([1, 0, 0, 0])))
            try await waitFor { frames.count == 4 }
            #expect(frames.first?.bytes == Data(raw.bytes))
            #expect(frames.map(\.touchBit) == [true, true, true, false])
            #expect(frames.allSatisfy { $0.buttonState == .released })
            #expect(frames.map(\.rotationDegrees) == [-0.2, 1, -6, 0])
            #expect(device.physicalRotationDegrees == -5.2)
        }

        @Test func rotationAndFeedbackResumeAfterStoppingAndReconnecting() async throws {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("dial-\(UUID().uuidString.prefix(10))")
            let manager = HIDDeviceManager()
            let device = SurfaceDialDevice(manager: manager, directionReversedProvider: { false })
            let momentum = ScrollMomentumController(emit: { _, _ in }, activityChanged: { active in
                if active { device.startContinuousFeedback() } else { device.stopContinuousFeedback() }
            })
            device.onReport = { report in
                momentum.ingest(
                    delta: Int(report.rotationDegrees),
                    velocity: 100,
                    axis: .vertical,
                    configuration: .init(pointsPerStep: 24),
                    hapticsEnabled: true
                )
            }
            device.onDisconnect = { momentum.cancel() }
            manager.useSimulator(at: url)
            defer { device.stop() }
            try await waitFor { FileManager.default.fileExists(atPath: url.path) }
            var angle = 0.0
            for _ in 0 ..< 2 {
                let peer = try DialSimulatorIPC.connect(to: url)
                var outputs: [Data] = []
                peer.receive(packet: { outputs.append($0) }, closed: {})
                try await waitFor { !outputs.isEmpty }
                for _ in 0 ..< 20 {
                    #expect(peer.send(Data([1, 0, 20, 0])))
                    angle += 2
                }
                try await waitFor { device.physicalRotationDegrees == angle && outputs.count >= 2 }
                momentum.cancel()
                try await waitFor { outputs.count >= 3 }
                #expect(peer.send(Data([1, 0, 246, 255])))
                angle -= 1
                try await waitFor { device.physicalRotationDegrees == angle && outputs.count >= 4 }
                #expect(outputs.dropFirst().map { HapticPlayback.Command(report: $0) } == [.continuous, .stop, .continuous])
                peer.close()
                try await waitFor { device.connectionState == .discovering && !momentum.isActive }
            }
        }

        @Test func rejectsConcurrentClientAndInvalidFrameThenAcceptsNewSession() async throws {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("dial-\(UUID().uuidString.prefix(10))")
            let manager = HIDDeviceManager()
            let device = SurfaceDialDevice(manager: manager)
            manager.useSimulator(at: url)
            defer { device.stop() }
            try await waitFor { FileManager.default.fileExists(atPath: url.path) }
            let first = try DialSimulatorIPC.connect(to: url)
            var configured = false
            var ended = false
            first.receive(packet: { _ in configured = true }, closed: { ended = true })
            try await waitFor { configured }
            let second = try DialSimulatorIPC.connect(to: url)
            var rejected = false
            second.receive(packet: { _ in Issue.record("Second simulator was admitted") }, closed: { rejected = true })
            try await waitFor { rejected }
            #expect(!ended)
            #expect(first.send(Data([1, 0, 5, 0])))
            #expect(first.send(Data([3, 1, 40, 0])))
            try await waitFor { ended && device.connectionState == .discovering }
            #expect(device.physicalRotationDegrees == 0.5)
            let next = try DialSimulatorIPC.connect(to: url)
            var packets: [Data] = []
            next.receive(packet: { packets.append($0) }, closed: {})
            try await waitFor { packets.count == 1 }
            #expect(next.send(Data([1, 0, 255, 255])))
            try await waitFor { device.physicalRotationDegrees == 0.4 }
            next.close()
        }
    }
#endif
