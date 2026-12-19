import CoreGraphics
import Darwin

struct SystemBrightnessOutput {
    let id: CGDirectDisplayID

    var brightness: Float? { DisplayServices.brightness(of: id) }

    func setBrightness(_ value: Float) -> Bool {
        DisplayServices.setBrightness(value, of: id)
    }
}

private enum DisplayServices {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let functions: (get: GetBrightness?, set: SetBrightness?) = {
        guard let handle = dlopen(
                  "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY | RTLD_LOCAL
              ), let get = dlsym(handle, "DisplayServicesGetBrightness"),
              let set = dlsym(handle, "DisplayServicesSetBrightness") else { return (nil, nil) }
        return (unsafeBitCast(get, to: GetBrightness.self), unsafeBitCast(set, to: SetBrightness.self))
    }()

    static func brightness(of display: CGDirectDisplayID) -> Float? {
        guard let get = functions.get else { return nil }
        var value: Float = 0
        guard get(display, &value) == 0, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    static func setBrightness(_ value: Float, of display: CGDirectDisplayID) -> Bool {
        guard let set = functions.set else { return false }
        return set(display, min(1, max(0, value))) == 0
    }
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
