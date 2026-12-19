import CoreGraphics
import Darwin

protocol BrightnessOutput {
    var id: CGDirectDisplayID { get }
    var brightness: Float? { get }
    func setBrightness(_ value: Float) -> Bool
}

struct SystemBrightnessOutput: BrightnessOutput {
    let id: CGDirectDisplayID

    static func preferred(
        main: CGDirectDisplayID = CGMainDisplayID(),
        builtIn: () -> CGDirectDisplayID? = activeBuiltIn,
        readable: (CGDirectDisplayID) -> Bool = { DisplayServices.brightness(of: $0) != nil }
    ) -> Self? {
        if readable(main) { return Self(id: main) }
        guard let panel = builtIn(), panel != main, readable(panel) else { return nil }
        return Self(id: panel)
    }

    private static func activeBuiltIn() -> CGDirectDisplayID? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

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

struct BrightnessActionController {
    private(set) var reachedLimit = false
    private var displayID: CGDirectDisplayID?
    private var lastReadback: Float?
    private var target = 0.0

    /// Tracks an unrounded target so small turns remain smooth on displays whose
    /// hardware reports coarse brightness levels.
    mutating func perform(_ gestures: [DialGesture], on output: any BrightnessOutput) -> BrightnessActionOutcome {
        reachedLimit = false
        guard let current = normalized(output.brightness) else { return .unsupported }

        if displayID != output.id || lastReadback != current {
            displayID = output.id
            target = Double(current)
        }

        var next = target
        for gesture in gestures {
            guard let turn = gesture.rotation else { continue }
            let divisor = turn.isPressed ? 1800.0 : 360.0
            next = min(1, max(0, next + Double(turn.delta) / divisor))
        }
        guard next != target else { return .measured(current) }
        guard !Task.isCancelled, output.setBrightness(Float(next)) else { return .unsupported }
        target = next
        guard let measured = normalized(output.brightness) else {
            lastReadback = nil
            return .unmeasured
        }
        lastReadback = measured
        reachedLimit = measured != current && (measured == 0 || measured == 1)
        return .measured(measured)
    }

    private func normalized(_ value: Float?) -> Float? {
        guard let value, value.isFinite else { return nil }
        return min(1, max(0, value))
    }
}

nonisolated enum BrightnessFeedback: Sendable {
    case measured(Float, reachedLimit: Bool)
    case unmeasured
    case keys([DialGesture], beginsTurn: Bool)
}

private actor DisplayMixer {
    private var output: SystemBrightnessOutput?
    private var controller = BrightnessActionController()
    private var hasNativeTarget = false

    func apply(_ gestures: [DialGesture], beginsTurn: Bool) -> BrightnessFeedback? {
        guard !Task.isCancelled else { return nil }
        if beginsTurn {
            output = .preferred()
            hasNativeTarget = false
        }
        guard let output else { return .keys(gestures, beginsTurn: beginsTurn) }
        switch controller.perform(gestures, on: output) {
        case let .measured(value):
            hasNativeTarget = true
            return .measured(value, reachedLimit: controller.reachedLimit)
        case .unmeasured:
            hasNativeTarget = true
            return .unmeasured
        case .unsupported:
            // Never redirect an in-progress turn to a different display or a system key.
            guard !hasNativeTarget else { return nil }
            self.output = nil
            return .keys(gestures, beginsTurn: beginsTurn)
        }
    }
}

extension LevelAdjustmentQueue where Feedback == BrightnessFeedback {
    convenience init() {
        let mixer = DisplayMixer()
        self.init { await mixer.apply($0, beginsTurn: $1) }
    }
}
