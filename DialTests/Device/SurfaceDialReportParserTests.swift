@testable import Dial
import Foundation
import Testing

struct SurfaceDialReportParserTests {
    private let parser = SurfaceDialReportParser()

    @Test func parsesCompactClockwiseReport() throws {
        let report = try parser.parse(Data([0x01, 0x00, 0x01]), timestamp: 42)

        #expect(report.buttonState == .released)
        #expect(report.rotationDelta == 1)
        #expect(report.timestamp == 42)
    }

    @Test func parsesCompactCounterclockwiseReport() throws {
        let report = try parser.parse(Data([0x01, 0x01, 0xFF]))

        #expect(report.buttonState == .pressed)
        #expect(report.rotationDelta == -1)
    }

    @Test func parsesFramedSignedSixteenBitRotation() throws {
        let report = try parser.parse(Data([0x01, 0x00, 0xFF, 0xFF]))

        #expect(report.rotationDelta == -1)
    }

    @Test func nativeCallbackMayIncludeReportID() throws {
        let report = try parser.parse(
            Data([0x01, 0x00, 0x01, 0x00]),
            reportID: 0x01
        )

        #expect(report.rotationDelta == 1)
    }

    @Test func parsesNativePressWithoutRotation() throws {
        let report = try parser.parse(
            Data([0x01, 0x00, 0x00]),
            reportID: 0x01
        )

        #expect(report.buttonState == .pressed)
        #expect(report.rotationDelta == 0)
    }

    @Test func parsesNativeSignedSixteenBitRotation() throws {
        let report = try parser.parse(
            Data([0x00, 0xFF, 0xFF]),
            reportID: 0x01
        )

        #expect(report.buttonState == .released)
        #expect(report.rotationDelta == -1)
    }

    @Test(arguments: [UInt8(0), 1, 2, 3]) func realContactAndButtonBitsAreIndependent(flags: UInt8) throws {
        let raw = Data([1, flags, 0xFE, 0xFF, 10, 11, 12, 13, 58])
        let parser = SurfaceDialReportParser(resolution: .tenths)
        let framed = try parser.parse(raw, reportID: 1)
        let unframed = try parser.parse(Data(raw.dropFirst()), reportID: 1)
        #expect(unframed == framed)
        #expect(framed.bytes == raw)
        #expect(framed.rotationDegrees == -0.2)
        #expect(framed.buttonState == (flags == 1 || flags == 3 ? .pressed : .released))
        #expect(framed.touchBit == (flags == 2 || flags == 3))
    }

    @Test func rejectsTruncatedReports() {
        #expect(throws: SurfaceDialReportError.reportTooShort(2)) {
            try parser.parse(Data([0x01, 0x00]))
        }
    }

    @Test func rejectsUnknownReportIDs() {
        #expect(throws: SurfaceDialReportError.unexpectedReportID(0x02)) {
            try parser.parse(Data([0x02, 0x00, 0x00]))
        }
    }
}
