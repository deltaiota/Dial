import Foundation
import IOKit.hid

struct HapticPlaybackGate {
    private(set) var isPlaying = false

    mutating func begin() -> Bool {
        guard !isPlaying else { return false }
        isPlaying = true
        return true
    }

    mutating func end() {
        isPlaying = false
    }
}

final class HIDDeviceManager: @unchecked Sendable {
    enum Event {
        case connected(DeviceIdentity)
        case disconnected
        case report(SurfaceDialReport, subdivisionsPerRotation: Int)
        case failure(HIDFailure)
    }

    struct DeviceIdentity: Equatable {
        let manufacturer: String
        let product: String
        let serialNumber: String?
    }

    struct HIDFailure: Error, Equatable {
        enum Operation: String {
            case createManager
            case openManager
            case featureReport
            case outputReport
            case inputReport
        }

        let operation: Operation
        let code: IOReturn
    }

    static let vendorID = 0x045E
    static let productID = 0x091B

    var eventHandler: (@Sendable (Event) -> Void)?

    private let queue = DispatchQueue(label: "d.iota.Dial.hid", qos: .userInteractive)
    private let parser = SurfaceDialReportParser()
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var isRunning = false
    private var restartAfterCancellation = false
    private var rotationFeedback: DialRotationFeedback = .none
    private var inputSubdivisionsPerRotation = DialRotationFeedback.none.subdivisionsPerRotation
    private var steppedHapticGate = HapticPlaybackGate()
    private var steppedHapticRelease: DispatchWorkItem?
    private var continuousFeedbackIsPlaying = false

    func start() {
        queue.async { [weak self] in
            guard let self else { return }
            if manager == nil {
                startOnQueue()
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            restartAfterCancellation = false
            stopOnQueue()
        }
    }

    func restart() {
        queue.async { [weak self] in
            guard let self else { return }
            restartAfterCancellation = true
            if isRunning {
                stopOnQueue()
            } else if manager == nil {
                restartAfterCancellation = false
                startOnQueue()
            }
        }
    }

    func configureRotationFeedback(_ feedback: DialRotationFeedback) {
        queue.async { [weak self] in
            self?.configureRotationFeedbackOnQueue(feedback)
        }
    }

    func playSteppedHaptic(repetitions: UInt8 = 1) {
        guard repetitions > 0 else { return }
        queue.async { [weak self] in
            self?.playSteppedHapticOnQueue(repetitions: repetitions)
        }
    }

    func startContinuousFeedback() {
        queue.async { [weak self] in
            self?.startContinuousFeedbackOnQueue()
        }
    }

    func stopContinuousFeedback() {
        queue.async { [weak self] in
            self?.stopContinuousFeedbackOnQueue()
        }
    }

    private func startOnQueue() {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !isRunning, manager == nil else { return }

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(0))
        self.manager = manager
        isRunning = true

        let matching: [String: Any] = [
            kIOHIDVendorIDKey: Self.vendorID,
            kIOHIDProductIDKey: Self.productID
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()

        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, deviceMatchedCallback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, deviceRemovedCallback, context)
        IOHIDManagerRegisterInputReportWithTimeStampCallback(manager, inputReportCallback, context)
        IOHIDManagerSetDispatchQueue(manager, queue)
        let managerAddress = Unmanaged.passUnretained(manager).toOpaque()
        IOHIDManagerSetCancelHandler(manager) { [weak self] in
            guard let self,
                  let currentManager = self.manager,
                  Unmanaged.passUnretained(currentManager).toOpaque() == managerAddress
            else {
                return
            }
            device = nil
            resetSteppedHapticPlayback()
            continuousFeedbackIsPlaying = false
            inputSubdivisionsPerRotation = DialRotationFeedback.none.subdivisionsPerRotation
            self.manager = nil
            eventHandler?(.disconnected)
            if restartAfterCancellation {
                restartAfterCancellation = false
                startOnQueue()
            }
        }

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        resetSteppedHapticPlayback()
        guard result == kIOReturnSuccess else {
            eventHandler?(.failure(.init(operation: .openManager, code: result)))
            IOHIDManagerCancel(manager)
            isRunning = false
            return
        }

        IOHIDManagerActivate(manager)
    }

    private func stopOnQueue() {
        dispatchPrecondition(condition: .onQueue(queue))
        guard isRunning, let manager else { return }

        isRunning = false
        resetSteppedHapticPlayback()
        stopContinuousFeedbackOnQueue()
        send(
            Self.detentReport(for: .none),
            type: kIOHIDReportTypeFeature,
            operation: .featureReport
        )
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        IOHIDManagerCancel(manager)
    }

    fileprivate func didMatch(_ device: IOHIDDevice, result: IOReturn) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard result == kIOReturnSuccess else {
            eventHandler?(.failure(.init(operation: .openManager, code: result)))
            return
        }

        self.device = device
        configureRotationFeedbackOnQueue(rotationFeedback, force: true)
        eventHandler?(.connected(identity(for: device)))
    }

    fileprivate func didRemove(_ device: IOHIDDevice) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let currentDevice = self.device, CFEqual(currentDevice, device) else { return }

        self.device = nil
        resetSteppedHapticPlayback()
        inputSubdivisionsPerRotation = DialRotationFeedback.none.subdivisionsPerRotation
        continuousFeedbackIsPlaying = false
        eventHandler?(.disconnected)
    }

    fileprivate func didReceiveReport(
        result: IOReturn,
        reportID: UInt32,
        report: UnsafeMutablePointer<UInt8>,
        length: CFIndex,
        timestamp: UInt64
    ) {
        guard result == kIOReturnSuccess else {
            return
        }
        guard length > 0 else { return }

        let data = Data(bytes: report, count: length)
        do {
            try eventHandler?(
                .report(
                    parser.parse(
                        data,
                        reportID: UInt32(reportID),
                        timestamp: timestamp
                    ),
                    subdivisionsPerRotation: inputSubdivisionsPerRotation
                )
            )
        } catch {
            return
        }
    }

    private func identity(for device: IOHIDDevice) -> DeviceIdentity {
        DeviceIdentity(
            manufacturer: stringProperty(kIOHIDManufacturerKey, on: device) ?? "Microsoft",
            product: stringProperty(kIOHIDProductKey, on: device) ?? "Surface Dial",
            serialNumber: stringProperty(kIOHIDSerialNumberKey, on: device)
        )
    }

    private func stringProperty(_ key: String, on device: IOHIDDevice) -> String? {
        IOHIDDeviceGetProperty(device, key as CFString) as? String
    }

    private func configureRotationFeedbackOnQueue(
        _ feedback: DialRotationFeedback,
        force: Bool = false
    ) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard force || feedback != rotationFeedback else { return }
        if rotationFeedback == .continuous, feedback != .continuous {
            stopContinuousFeedbackOnQueue()
        }
        rotationFeedback = feedback
        if send(
            Self.detentReport(for: feedback),
            type: kIOHIDReportTypeFeature,
            operation: .featureReport
        ) {
            inputSubdivisionsPerRotation = feedback.subdivisionsPerRotation
        }
    }

    private func playSteppedHapticOnQueue(repetitions: UInt8) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard steppedHapticGate.begin() else { return }
        send(
            Self.outputReport(mode: .buzz, repetitions: repetitions),
            type: kIOHIDReportTypeOutput,
            operation: .outputReport
        )
        let release = DispatchWorkItem { [weak self] in
            self?.steppedHapticGate.end()
            self?.steppedHapticRelease = nil
        }
        steppedHapticRelease = release
        queue.asyncAfter(
            deadline: .now() + .milliseconds(45 * Int(repetitions)),
            execute: release
        )
    }

    private func resetSteppedHapticPlayback() {
        dispatchPrecondition(condition: .onQueue(queue))
        steppedHapticRelease?.cancel()
        steppedHapticRelease = nil
        steppedHapticGate.end()
    }

    private func startContinuousFeedbackOnQueue() {
        dispatchPrecondition(condition: .onQueue(queue))
        guard device != nil, rotationFeedback == .continuous, !continuousFeedbackIsPlaying else { return }
        continuousFeedbackIsPlaying = true
        send(
            Self.outputReport(mode: .continuous, repetitions: 1),
            type: kIOHIDReportTypeOutput,
            operation: .outputReport
        )
    }

    private func stopContinuousFeedbackOnQueue() {
        dispatchPrecondition(condition: .onQueue(queue))
        guard continuousFeedbackIsPlaying else { return }
        continuousFeedbackIsPlaying = false
        send(
            Self.outputReport(mode: .none, repetitions: 1),
            type: kIOHIDReportTypeOutput,
            operation: .outputReport
        )
    }

    enum HapticsMode: UInt8 {
        case none = 0x02
        case buzz = 0x03
        case continuous = 0x04
    }

    static func detentReport(for feedback: DialRotationFeedback) -> [UInt8] {
        let steps = UInt16(feedback.subdivisionsPerRotation)
        let mode: HapticsMode = if case .stepped = feedback {
            .buzz
        } else {
            .none
        }
        return [
            0x01,
            UInt8(truncatingIfNeeded: steps),
            UInt8(truncatingIfNeeded: steps >> 8),
            0x00,
            mode.rawValue,
            0x00,
            0x00,
            0x00
        ]
    }

    static func outputReport(mode: HapticsMode, repetitions: UInt8) -> [UInt8] {
        [0x01, repetitions - 1, mode.rawValue, 0x00, 0x00]
    }

    @discardableResult
    private func send(
        _ report: [UInt8],
        type: IOHIDReportType,
        operation: HIDFailure.Operation
    ) -> Bool {
        guard let device else { return false }
        let result = report.withUnsafeBytes { bytes in
            IOHIDDeviceSetReport(
                device,
                type,
                0x01,
                bytes.bindMemory(to: UInt8.self).baseAddress!,
                report.count
            )
        }
        guard result == kIOReturnSuccess else {
            eventHandler?(.failure(.init(operation: operation, code: result)))
            return false
        }
        return true
    }
}

private let deviceMatchedCallback: IOHIDDeviceCallback = { context, result, _, device in
    guard let context else { return }
    Unmanaged<HIDDeviceManager>.fromOpaque(context).takeUnretainedValue().didMatch(device, result: result)
}

private let deviceRemovedCallback: IOHIDDeviceCallback = { context, _, _, device in
    guard let context else { return }
    Unmanaged<HIDDeviceManager>.fromOpaque(context).takeUnretainedValue().didRemove(device)
}

private let inputReportCallback: IOHIDReportWithTimeStampCallback = {
    context,
    result,
    _,
    _,
    reportID,
    report,
    length,
    timestamp in
    guard let context else { return }
    Unmanaged<HIDDeviceManager>.fromOpaque(context).takeUnretainedValue().didReceiveReport(
        result: result,
        reportID: reportID,
        report: report,
        length: length,
        timestamp: timestamp
    )
}
