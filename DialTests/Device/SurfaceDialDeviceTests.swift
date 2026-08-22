@testable import Dial
import Foundation
import Testing

@MainActor
struct SurfaceDialDeviceTests {
    @Test func retainsLatestPhysicalRotationAcrossZeroReports() {
        let device = SurfaceDialDevice()
        defer { device.stop() }

        device.accept(
            .init(buttonState: .released, rotationDelta: 1, timestamp: 1, bytes: Data([0x01])),
            subdivisionsPerRotation: 8
        )
        device.accept(.init(buttonState: .pressed, rotationDelta: 0, timestamp: 2, bytes: Data([0x00])))

        #expect(device.lastReport?.rotationDelta == 0)
        #expect(device.lastReport?.buttonState == .pressed)
        #expect(device.latestPhysicalRotationDegrees == 45)
        #expect(device.physicalRotationDegrees == 45)
    }

    @Test func newerPhysicalRotationReplacesPreviousDirection() {
        let device = SurfaceDialDevice()
        defer { device.stop() }

        device.accept(.init(buttonState: .released, rotationDelta: 1, timestamp: 1, bytes: Data()))
        device.accept(.init(buttonState: .released, rotationDelta: -2, timestamp: 2, bytes: Data()))

        #expect(device.latestPhysicalRotationDegrees == -2)
        #expect(device.physicalRotationDegrees == -1)
    }

    @Test func physicalRotationSurvivesResolutionChanges() {
        let device = SurfaceDialDevice()
        defer { device.stop() }

        device.accept(
            .init(buttonState: .released, rotationDelta: 1, timestamp: 1, bytes: Data()),
            subdivisionsPerRotation: 8
        )
        device.accept(
            .init(buttonState: .released, rotationDelta: -10, timestamp: 2, bytes: Data()),
            subdivisionsPerRotation: 360
        )

        #expect(device.physicalRotationDegrees == 35)
        #expect(device.lastReport?.rotationDelta == -10)
        #expect(device.latestPhysicalRotationDegrees == -10)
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
        device.process(report, subdivisionsPerRotation: 8)

        #expect(routedDelta == -3)
        #expect(device.lastReport == report)
        #expect(device.physicalRotationDegrees == 135)
        #expect(device.latestPhysicalRotationDegrees == 135)
    }
}
