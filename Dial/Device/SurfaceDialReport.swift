import CoreAudio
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

    /// Queued Bluetooth reports still describe physical movement, but no longer represent live gestures.
    func isDelayed(at now: UInt64) -> Bool {
        timestamp > 0 && now > timestamp && now - timestamp > Self.maximumAge
    }

    private static let maximumAge = AudioConvertNanosToHostTime(250_000_000)
}

enum SurfaceDialReportError: Error, Equatable {
    case unexpectedReportID(UInt8)
    case reportTooShort(Int)
}
