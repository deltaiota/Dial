import CoreAudio
import Foundation

struct SurfaceDialReport: Equatable {
    enum Resolution: Int, Codable {
        case threeDegrees = 120
        case twoDegrees = 180
        case degrees = 360
        case tenths = 3600
    }

    enum ButtonState: Equatable {
        case pressed
        case released
    }

    let buttonState: ButtonState
    let rotationDelta: Int
    let timestamp: UInt64
    let bytes: Data
    var resolution: Resolution = .degrees

    var rotationTenths: Int { rotationDelta * (Resolution.tenths.rawValue / resolution.rawValue) }
    var rotationDegrees: Double { Double(rotationTenths) / 10 }

    /// Raw Digitizer/Touch on the BLE puck, not a screen contact or a hand-presence signal.
    var touchBit: Bool { bytes.count >= 2 && bytes[bytes.startIndex + 1] & 0x02 != 0 }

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
