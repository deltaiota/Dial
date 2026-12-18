import Foundation
import IOKit.hid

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

    /// Feature 1: 360 units/turn, no automatic detents, 5 s cutoff, 80 ms retrigger period.
    static let configuration: [UInt8] = [1, 0x68, 1, 0, 2, 5, 80, 0]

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

/// IOKit borrows the report buffer through completion, including an abort on removal.
final class HIDReportWrite: @unchecked Sendable {
    let command: HapticPlayback.Command?
    private let data: NSData
    private let device: IOHIDDevice
    private let completion: @Sendable (HIDReportWrite, IOReturn) -> Void

    init(device: IOHIDDevice, command: HapticPlayback.Command?, completion: @escaping @Sendable (HIDReportWrite, IOReturn) -> Void) {
        self.device = device
        self.command = command
        self.data = (command?.bytes ?? HapticPlayback.configuration).withUnsafeBytes {
            NSData(bytes: $0.baseAddress, length: $0.count)
        }
        self.completion = completion
    }

    func submit() {
        let context = Unmanaged.passRetained(self)
        let result = IOHIDDeviceSetReportWithCallback(
            device, command == nil ? kIOHIDReportTypeFeature : kIOHIDReportTypeOutput, 1,
            data.bytes.assumingMemoryBound(to: UInt8.self), data.length, 500,
            { context, result, _, _, _, _, _ in
                guard let context else { return }
                let write = Unmanaged<HIDReportWrite>.fromOpaque(context).takeRetainedValue()
                write.completion(write, result)
            }, context.toOpaque()
        )
        if result != kIOReturnSuccess {
            context.release()
            completion(self, result)
        }
    }
}
