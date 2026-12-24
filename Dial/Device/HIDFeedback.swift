import Foundation
import IOKit.hid

struct DetentFeedback {
    private var previousStep: ContinuousClock.Instant?

    mutating func shouldPulse(steps: Int, at now: ContinuousClock.Instant) -> Bool {
        // Track crossings, not pulses: a fast sweep stays quiet until it slows down.
        defer { previousStep = now }
        guard steps == 1 || steps == -1 else { return false }
        guard let previousStep else { return true }
        return now - previousStep >= .milliseconds(150)
    }
}

struct HapticPlayback {
    enum Command: Equatable {
        case click(UInt8)
        case continuous
        case stop

        init?(report: Data) {
            guard report.count == 5, report[0] == 1 else { return nil }
            switch report[2] {
            case 2: self = .stop
            case 3 where report[1] < .max: self = .click(report[1] + 1)
            case 4: self = .continuous
            default: return nil
            }
        }

        var bytes: [UInt8] {
            switch self {
            case let .click(count): [1, count - 1, 3, 0, 0]
            case .continuous: [1, 0, 4, 0, 0]
            case .stop: [1, 0, 2, 0, 0]
            }
        }
    }

    /// Simulator packets always use tenths, even when replaying a variable-resolution recording.
    static let configuration = feature(.tenths)

    static func feature(_ resolution: SurfaceDialReport.Resolution, stopPlayback: Bool = false) -> [UInt8] {
        let units = resolution.rawValue
        return [1, UInt8(truncatingIfNeeded: units), UInt8(units >> 8), 0, stopPlayback ? 2 : 0, 5, 80, 0]
    }

    private var renewAt: ContinuousClock.Instant?
    private var nextClick: ContinuousClock.Instant?
    private var needsStop = false
    private var pending: Command?

    mutating func start() {
        guard renewAt == nil else { return }
        pending = .continuous
    }

    mutating func rotation(at now: ContinuousClock.Instant) {
        // Only fresh motion can extend a buzz. An idle or stalled host cannot keep the motor on.
        if let renewAt, now >= renewAt { pending = .continuous }
    }

    mutating func stop() {
        if needsStop {
            pending = .stop
        } else if pending == .continuous {
            pending = nil
        }
        renewAt = nil
    }

    mutating func click(_ repetitions: UInt8, at now: ContinuousClock.Instant) {
        guard repetitions > 0, renewAt == nil, pending != .continuous else { return }
        if let nextClick, now < nextClick { return }
        pending = .click(repetitions)
    }

    mutating func take(at now: ContinuousClock.Instant) -> Command? {
        guard let command = pending else { return nil }
        pending = nil
        needsStop = command == .continuous
        switch command {
        case .continuous: renewAt = now + .seconds(3)
        case let .click(count): nextClick = now + .milliseconds(45 * Int(count))
        case .stop: break
        }
        return command
    }

    mutating func failed(_ command: Command, at now: ContinuousClock.Instant) {
        if command == .continuous, renewAt != nil { renewAt = now + .milliseconds(250) }
    }
}

/// Submitted on the write queue, never on IOKit's input notification queue.
final class HIDReportWrite: @unchecked Sendable {
    enum Request {
        case configure(SurfaceDialReport.Resolution)
        case adjustResolution(SurfaceDialReport.Resolution)
        case resetResolution(SurfaceDialReport.Resolution)
        case restoreResolution(SurfaceDialReport.Resolution)
        case feedback(HapticPlayback.Command)

        var bytes: [UInt8] {
            switch self {
            case let .configure(resolution), let .adjustResolution(resolution), let .restoreResolution(resolution):
                HapticPlayback.feature(resolution)
            case let .resetResolution(resolution): HapticPlayback.feature(resolution, stopPlayback: true)
            case let .feedback(command): command.bytes
            }
        }

        var type: IOHIDReportType {
            if case .feedback = self { return kIOHIDReportTypeOutput }
            return kIOHIDReportTypeFeature
        }
    }

    let request: Request
    private let device: IOHIDDevice

    init(device: IOHIDDevice, request: Request) {
        self.device = device
        self.request = request
    }

    func submit() -> IOReturn {
        let bytes = request.bytes
        let result = IOHIDDeviceSetReport(device, request.type, 1, bytes, bytes.count)
        #if DEBUG
            // A successful write alone doesn't establish the scale for a hardware comparison.
            if case .configure = request, HIDDeviceManager.inspectionResolution != nil, result == kIOReturnSuccess {
                var actual = [UInt8](repeating: 0, count: bytes.count)
                actual[0] = 1
                var length = actual.count
                let status = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 1, &actual, &length)
                guard status == kIOReturnSuccess else { return status }
                guard length == bytes.count, actual == bytes else { return kIOReturnIOError }
            }
        #endif
        return result
    }
}
