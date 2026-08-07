import Foundation

struct SurfaceDialReportParser {
    func parse(_ data: Data, timestamp: UInt64 = 0) throws -> SurfaceDialReport {
        guard data.count >= 3 else {
            throw SurfaceDialReportError.reportTooShort(data.count)
        }
        guard data[0] == 0x01 else {
            throw SurfaceDialReportError.unexpectedReportID(data[0])
        }

        let buttonState: SurfaceDialReport.ButtonState = data[1] & 0x01 == 0x01 ? .pressed : .released
        let rotationDelta = rotationDelta(in: data)

        return SurfaceDialReport(
            buttonState: buttonState,
            rotationDelta: rotationDelta,
            timestamp: timestamp,
            bytes: data
        )
    }

    private func rotationDelta(in data: Data) -> Int {
        if data.count >= 4 {
            let extendedDelta = Int(Int8(bitPattern: data[3]))
            if extendedDelta != 0 {
                return extendedDelta
            }
        }

        return Int(Int8(bitPattern: data[2]))
    }
}
