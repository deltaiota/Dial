import CoreGraphics
import Darwin

@MainActor
protocol BrightnessOutput {
    var id: CGDirectDisplayID { get }
    var brightness: Float? { get }
    func setBrightness(_ value: Float) -> Bool
}

@MainActor
struct SystemBrightnessOutput: BrightnessOutput {
    let id: CGDirectDisplayID

    init(id: CGDirectDisplayID = CGMainDisplayID()) {
        self.id = id
    }

    var brightness: Float? { DisplayServices.brightness(of: id) }

    func setBrightness(_ value: Float) -> Bool {
        DisplayServices.setBrightness(value, of: id)
    }
}

@MainActor
private enum DisplayServices {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
        RTLD_LAZY | RTLD_LOCAL
    )
    private static let get: GetBrightness? = symbol("DisplayServicesGetBrightness")
    private static let set: SetBrightness? = symbol("DisplayServicesSetBrightness")

    static func brightness(of display: CGDirectDisplayID) -> Float? {
        guard let get else { return nil }
        var value: Float = 0
        guard get(display, &value) == 0, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    static func setBrightness(_ value: Float, of display: CGDirectDisplayID) -> Bool {
        guard let set else { return false }
        return set(display, min(1, max(0, value))) == 0
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
}

enum BrightnessActionOutcome: Equatable {
    case measured(Float)
    case unmeasured
    case unsupported
}

struct BrightnessKeyStepper {
    private var remainder = 0
    private var pressed = false

    mutating func takeStep(_ gesture: DialGesture, stepsPerRotation: Int) -> Bool {
        guard let turn = gesture.rotation else { return false }
        if pressed != turn.isPressed {
            pressed = turn.isPressed
            remainder = 0
        }
        let threshold = pressed ? 1800 : 360
        remainder += turn.delta * stepsPerRotation
        guard abs(remainder) >= threshold else { return false }
        remainder %= threshold
        return true
    }
}

@MainActor
struct BrightnessActionController {
    private(set) var reachedLimit = false
    private var displayID: CGDirectDisplayID?
    private var lastReadback: Float?
    private var target = 0.0

    /// Tracks an unrounded target so small turns remain smooth on displays whose
    /// hardware reports coarse brightness levels.
    mutating func perform(_ gesture: DialGesture, on output: any BrightnessOutput) -> BrightnessActionOutcome {
        reachedLimit = false
        guard let turn = gesture.rotation, turn.delta != 0, let current = normalized(output.brightness) else { return .unsupported }

        if displayID != output.id || lastReadback != current {
            displayID = output.id
            target = Double(current)
        }

        let previous = target
        let divisor = turn.isPressed ? 1800.0 : 360.0
        let next = min(1, max(0, previous + Double(turn.delta) / divisor))
        if next != previous {
            guard output.setBrightness(Float(next)) else { return .unsupported }
            target = next
        }

        guard let measured = normalized(output.brightness) else { return .unmeasured }
        lastReadback = measured
        reachedLimit = measured != current && (measured == 0 || measured == 1)
        return .measured(measured)
    }

    private func normalized(_ value: Float?) -> Float? {
        guard let value, value.isFinite else { return nil }
        return min(1, max(0, value))
    }
}
