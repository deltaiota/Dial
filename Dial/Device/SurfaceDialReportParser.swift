import Foundation

struct SurfaceDialReportParser {
    var resolution: SurfaceDialReport.Resolution = .degrees

    func parse(_ data: Data, timestamp: UInt64 = 0) throws -> SurfaceDialReport {
        guard data.count >= 3 else {
            throw SurfaceDialReportError.reportTooShort(data.count)
        }
        guard data[0] == 0x01 else {
            throw SurfaceDialReportError.unexpectedReportID(data[0])
        }
        return parsePayload(data.dropFirst(), framedData: data, timestamp: timestamp)
    }

    func parse(
        _ report: Data,
        reportID: UInt32,
        timestamp: UInt64 = 0
    ) throws -> SurfaceDialReport {
        guard reportID == 0x01 else {
            throw SurfaceDialReportError.unexpectedReportID(UInt8(truncatingIfNeeded: reportID))
        }

        // An unframed eight-byte payload can start with 1 (button down, Touch clear).
        if report.first == UInt8(reportID), report.count >= 4, report.count != 8 {
            return try parse(report, timestamp: timestamp)
        }

        guard report.count >= 3 else {
            throw SurfaceDialReportError.reportTooShort(report.count)
        }
        var framedData = Data([UInt8(reportID)])
        framedData.append(report)
        return parsePayload(report[...], framedData: framedData, timestamp: timestamp)
    }

    private func parsePayload(
        _ payload: Data.SubSequence,
        framedData: Data,
        timestamp: UInt64
    ) -> SurfaceDialReport {
        let buttonState: SurfaceDialReport.ButtonState = payload[payload.startIndex] & 0x01 == 0x01 ? .pressed : .released
        let lowIndex = payload.index(after: payload.startIndex)
        let rotationDelta: Int
        if payload.indices.contains(payload.index(after: lowIndex)) {
            let highIndex = payload.index(after: lowIndex)
            let rawDelta = UInt16(payload[lowIndex]) | UInt16(payload[highIndex]) << 8
            rotationDelta = Int(Int16(bitPattern: rawDelta))
        } else {
            rotationDelta = Int(Int8(bitPattern: payload[lowIndex]))
        }

        return SurfaceDialReport(
            buttonState: buttonState,
            rotationDelta: rotationDelta,
            timestamp: timestamp,
            bytes: framedData,
            resolution: resolution
        )
    }
}
