@testable import Dial
import Foundation
import Testing

@MainActor
struct SurfaceDialDeviceTests {
    @Test func resetsDisplayedRotationAfterIdle() async throws {
        let device = SurfaceDialDevice(rotationIdleDelay: .milliseconds(10))
        defer { device.stop() }
        let report = SurfaceDialReport(
            buttonState: .pressed,
            rotationDelta: 3,
            timestamp: 1,
            bytes: Data([0x01, 0x01, 0x03])
        )

        device.accept(report)
        #expect(device.lastReport?.rotationDelta == 3)
        #expect(device.displayedRotationDelta == 3)
        #expect(device.rawRotationDegrees == 3)

        try await Task.sleep(for: .milliseconds(30))

        #expect(device.lastReport == report)
        #expect(device.displayedRotationDelta == 0)
        #expect(device.rawRotationDegrees == 3)
    }

    @Test func zeroReportsDoNotEraseActiveRotationBeforeIdle() async throws {
        let device = SurfaceDialDevice(rotationIdleDelay: .milliseconds(30))
        defer { device.stop() }

        device.accept(.init(buttonState: .released, rotationDelta: 2, timestamp: 1, bytes: Data([0x02])))
        device.accept(.init(buttonState: .pressed, rotationDelta: 0, timestamp: 2, bytes: Data([0x00])))

        #expect(device.lastReport?.rotationDelta == 0)
        #expect(device.lastReport?.buttonState == .pressed)
        #expect(device.displayedRotationDelta == 2)

        try await Task.sleep(for: .milliseconds(50))
        #expect(device.displayedRotationDelta == 0)
    }

    @Test func newerRotationCancelsEarlierIdleReset() async throws {
        let device = SurfaceDialDevice(rotationIdleDelay: .milliseconds(40))
        defer { device.stop() }

        device.accept(.init(buttonState: .released, rotationDelta: 1, timestamp: 1, bytes: Data()))
        try await Task.sleep(for: .milliseconds(20))
        device.accept(.init(buttonState: .released, rotationDelta: 2, timestamp: 2, bytes: Data()))
        try await Task.sleep(for: .milliseconds(25))

        #expect(device.displayedRotationDelta == 2)

        try await Task.sleep(for: .milliseconds(30))
        #expect(device.displayedRotationDelta == 0)
    }

    @Test func accumulatesRawPhysicalRotation() {
        let device = SurfaceDialDevice(rotationIdleDelay: .seconds(1))
        defer { device.stop() }

        device.accept(.init(buttonState: .released, rotationDelta: 4, timestamp: 1, bytes: Data()))
        device.accept(.init(buttonState: .released, rotationDelta: -1, timestamp: 2, bytes: Data()))

        #expect(device.rawRotationDegrees == 3)
        #expect(device.lastReport?.rotationDelta == -1)
        #expect(device.displayedRotationDelta == -1)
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
            rotationIdleDelay: .seconds(1),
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
        #expect(device.rawRotationDegrees == 3)
    }
}
