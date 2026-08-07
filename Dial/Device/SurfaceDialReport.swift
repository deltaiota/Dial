import Foundation

struct SurfaceDialReport: Equatable {
    enum ButtonState: Equatable {
        case pressed
        case released
    }

    let buttonState: ButtonState
    let rotationDelta: Int
    let timestamp: UInt64
    let bytes: Data
}

enum SurfaceDialReportError: Error, Equatable {
    case unexpectedReportID(UInt8)
    case reportTooShort(Int)
}
