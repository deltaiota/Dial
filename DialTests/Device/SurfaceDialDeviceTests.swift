import CoreAudio
@testable import Dial
import Foundation
import IOKit.hid
import Testing

@MainActor
struct SurfaceDialDeviceTests {
    #if DEBUG
        @Test(arguments: [(1512, 15900), (677, 3795), (150, 1278)], [SurfaceDialReport.Resolution.tenths, .degrees, .twoDegrees, .threeDegrees])
        func completeTurnSurvivesDifferentReportDensities(
            sweep: (frames: Int, milliseconds: Int), resolution: SurfaceDialReport.Resolution
        ) async throws {
            let parser = SurfaceDialReportParser(resolution: resolution)
            let device = SurfaceDialDevice(directionReversedProvider: { false })
            let recognizer = DialGestureRecognizer()
            var recognized = 0
            recognizer.handler = { gesture in
                if case let .rotation(delta, _) = gesture { recognized += delta }
            }
            device.onReport = { recognizer.process($0) }
            let frames = sweep.frames
            let intervalNS = UInt64(sweep.milliseconds * 1_000_000 / frames)
            var previous = 0
            for index in 1 ... frames {
                let position = -resolution.rawValue * index / frames
                let delta = Int16(position - previous)
                previous = position
                let bytes = Data([
                    1, 2, UInt8(truncatingIfNeeded: delta), UInt8(truncatingIfNeeded: delta >> 8), 10, 11, 12, 13, 58
                ])
                let time = AudioConvertNanosToHostTime(UInt64(index) * intervalNS)
                try device.process(parser.parse(bytes, reportID: 1, timestamp: time), receivedAt: time)
            }
            await recognizer.finishReplay()
            #expect(device.physicalRotationDegrees == -360)
            #expect(recognized == -360)
        }
    #endif

    @Test func queuedEventsCannotReviveAStoppedSession() async throws {
        let manager = HIDDeviceManager(serialNumber: UUID().uuidString)
        let device = SurfaceDialDevice(manager: manager)
        var reports = 0
        var disconnects = 0
        device.onReport = { _ in reports += 1 }
        device.onDisconnect = { disconnects += 1 }
        device.start()
        device.stop()

        let identity = HIDDeviceManager.DeviceIdentity(manufacturer: "Old", product: "Session", serialNumber: nil)
        manager.eventHandler?(.connected(identity))
        manager.eventHandler?(.report(.init(buttonState: .pressed, rotationDelta: 9, timestamp: 1, bytes: Data())))
        manager.eventHandler?(.failure(.init(operation: .inputReport, code: kIOReturnAborted)))
        try await Task.sleep(for: .milliseconds(20))

        #expect(device.connectionState == .stopped)
        #expect(device.lastReport == nil)
        #expect(reports == 0)
        #expect(disconnects == 0)
    }

    @Test func reconnectingDropsReportsFromThePreviousSession() async throws {
        let manager = HIDDeviceManager(serialNumber: UUID().uuidString)
        let device = SurfaceDialDevice(manager: manager)
        var reports = 0
        device.onReport = { _ in reports += 1 }
        device.start()
        try await Task.sleep(for: .milliseconds(20))
        manager.eventHandler?(.connected(.init(manufacturer: "Microsoft", product: "Surface Dial", serialNumber: nil)))
        try await Task.sleep(for: .milliseconds(20))
        guard case .connected = device.connectionState else {
            Issue.record("Expected the initial session to be connected")
            device.stop()
            return
        }

        manager.eventHandler?(.failure(.init(operation: .inputReport, code: kIOReturnAborted)))
        manager.eventHandler?(.report(.init(buttonState: .released, rotationDelta: 12, timestamp: 1, bytes: Data())))
        device.reconnect()
        try await Task.sleep(for: .milliseconds(20))

        #expect(device.lastReport == nil)
        #expect(reports == 0)
        #expect(device.connectionState == .discovering)
        device.stop()
    }

    @Test func stopClearsDelayedBurstStateForTheNextSession() {
        let device = SurfaceDialDevice()
        var delays = 0
        device.onInputDelay = { delays += 1 }
        let timestamp: UInt64 = 1
        let arrival = timestamp + AudioConvertNanosToHostTime(1_000_000_000)
        let report = SurfaceDialReport(buttonState: .released, rotationDelta: 1, timestamp: timestamp, bytes: Data())

        device.process(report, receivedAt: arrival)
        device.stop()
        device.process(report, receivedAt: arrival)

        #expect(delays == 2)
    }

    @Test func retainsLatestPhysicalRotationAcrossZeroReports() {
        let device = SurfaceDialDevice()
        defer { device.stop() }

        device.process(.init(buttonState: .released, rotationDelta: 45, timestamp: 1, bytes: Data()))
        device.process(.init(buttonState: .pressed, rotationDelta: 0, timestamp: 2, bytes: Data()))

        #expect(device.lastReport?.rotationDelta == 0)
        #expect(device.lastReport?.buttonState == .pressed)
        #expect(device.latestPhysicalRotationDegrees == 45)
        #expect(device.physicalRotationDegrees == 45)
    }

    @Test func idleClearsOnlyTheDirectionAndDoesNotSwallowTheNextTurn() async throws {
        let device = SurfaceDialDevice()
        var deltas: [Int] = []
        device.onReport = { deltas.append($0.rotationDelta) }
        device.process(.init(buttonState: .released, rotationDelta: 6, timestamp: 1, bytes: Data()))
        try await Task.sleep(for: .milliseconds(300))
        #expect(device.latestPhysicalRotationDegrees == 0)
        #expect(device.physicalRotationDegrees == 6)
        device.process(.init(buttonState: .released, rotationDelta: 2, timestamp: 2, bytes: Data()))
        #expect(device.latestPhysicalRotationDegrees == 2)
        #expect(device.physicalRotationDegrees == 8)
        #expect(deltas == [6, 2])
    }

    @Test func delayedBurstsUpdateRawAngleWithoutReplayingActionsOrHaptics() {
        let device = SurfaceDialDevice(directionReversedProvider: { false })
        let start: UInt64 = 1
        let arrival = start + AudioConvertNanosToHostTime(5_000_000_000)
        var cancellations = 0
        var routed: [Int] = []
        device.onInputDelay = { cancellations += 1 }
        device.onReport = { routed.append($0.rotationDelta) }
        for _ in 0 ..< 450 {
            device.process(.init(buttonState: .pressed, rotationDelta: 1, timestamp: start, bytes: Data()), receivedAt: arrival)
        }
        device.process(.init(buttonState: .released, rotationDelta: -3, timestamp: arrival, bytes: Data()), receivedAt: arrival)
        #expect(cancellations == 1)
        #expect(device.physicalRotationDegrees == 447)
        #expect(routed == [-3])
    }

    @Test func newerPhysicalRotationReplacesPreviousDirection() {
        let device = SurfaceDialDevice()
        defer { device.stop() }

        device.process(.init(buttonState: .released, rotationDelta: 1, timestamp: 1, bytes: Data()))
        device.process(.init(buttonState: .released, rotationDelta: -2, timestamp: 2, bytes: Data()))

        #expect(device.latestPhysicalRotationDegrees == -2)
        #expect(device.physicalRotationDegrees == -1)
    }

    @Test(arguments: [true, false])
    func physicalReportTracksMotionBetweenReversedSteps(haptics: Bool) throws {
        let device = SurfaceDialDevice(directionReversedProvider: { true })
        let recognizer = DialGestureRecognizer()
        var transformer = ActionInputTransformer(stepsPerRotation: 8)
        var action = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.missionControlID })
        action.sensitivity = 0.5
        action.hapticsEnabled = haptics
        var steps: [Int] = []
        device.onReport = { recognizer.process($0) }
        recognizer.handler = { input in
            guard case let .rotation(degrees, velocity) = input else { return }
            let turn = DialGesture.rotation(delta: degrees, velocity: velocity)
            if case let .rotation(delta, _) = transformer.transform(turn, for: action, actionsDirectionReversed: false) {
                steps.append(delta)
            }
        }

        device.process(.init(buttonState: .released, rotationDelta: 10, timestamp: 1, bytes: Data()))
        #expect(device.physicalRotationDegrees == 10)
        #expect(steps.isEmpty)
        device.process(.init(buttonState: .released, rotationDelta: -7, timestamp: 2, bytes: Data()))
        #expect(device.physicalRotationDegrees == 3)
        #expect(device.latestPhysicalRotationDegrees == -7)
        #expect(steps.isEmpty)
        device.process(.init(buttonState: .released, rotationDelta: 87, timestamp: 3, bytes: Data()))
        #expect(device.physicalRotationDegrees == 90)
        #expect(steps == [-1])
    }

    @Test func routesReversedInputWithoutChangingPhysicalReport() {
        let report = SurfaceDialReport(
            buttonState: .released,
            rotationDelta: 4,
            timestamp: 7,
            bytes: Data([0x01, 0x00, 0x04])
        )

        let routed = SurfaceDialDevice.routedReport(report, directionReversed: true)

        #expect(routed.rotationDelta == -4)
        #expect(routed.buttonState == report.buttonState)
        #expect(routed.timestamp == report.timestamp)
        #expect(routed.bytes == report.bytes)
        #expect(SurfaceDialDevice.routedReport(report, directionReversed: false) == report)
    }

    @Test func deviceEmitsReversedInputToConsumers() {
        let device = SurfaceDialDevice(
            directionReversedProvider: { true }
        )
        defer { device.stop() }
        var routedDelta: Int?
        device.onReport = { routedDelta = $0.rotationDelta }
        let report = SurfaceDialReport(
            buttonState: .released,
            rotationDelta: 3,
            timestamp: 1,
            bytes: Data()
        )
        device.process(report)

        #expect(routedDelta == -3)
        #expect(device.lastReport == report)
        #expect(device.physicalRotationDegrees == 3)
        #expect(device.latestPhysicalRotationDegrees == 3)
    }
}
