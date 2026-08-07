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

    @Test func prefersExtendedRotationByte() throws {
        let report = try parser.parse(Data([0x01, 0x00, 0x01, 0xFF]))

        #expect(report.rotationDelta == -1)
    }

    @Test func fallsBackToCompactByteWhenExtendedByteIsZero() throws {
        let report = try parser.parse(Data([0x01, 0x00, 0xFF, 0x00]))

        #expect(report.rotationDelta == -1)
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
