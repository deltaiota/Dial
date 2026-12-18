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
        case report(SurfaceDialReport)
        #if DEBUG
            case simulatorCancelled
        #endif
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
    private let serialNumber: String?

    init(serialNumber: String? = nil) {
        self.serialNumber = serialNumber
    }

    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var isRunning = false
    private var restartAfterCancellation = false
    private var steppedHapticGate = HapticPlaybackGate()
    private var steppedHapticRelease: DispatchWorkItem?
    private var continuousFeedbackIsPlaying = false

    #if DEBUG
        private var simulatorURL: URL?
        private var listener: DialSimulatorIPC.Listener?
        private var simulator: DialSimulatorIPC?

        func useSimulator(at url: URL?) {
            queue.async { [weak self] in
                guard let self, simulatorURL != url else { return }
                simulatorURL = url
                restartOnQueue()
            }
        }

        private func startSimulator(at url: URL) {
            do {
                listener = try DialSimulatorIPC.Listener(url: url, queue: queue) { [weak self] peer in
                    guard let self, simulator == nil else { return peer.close() }
                    simulator = peer
                    peer.receive { [weak self, weak peer] data in
                        guard let self, let peer, simulator === peer else { return }
                        if data == DialSimulatorIPC.cancelInput {
                            stopContinuousFeedbackOnQueue()
                            resetSteppedHapticPlayback()
                            eventHandler?(.simulatorCancelled)
                            return
                        }
                        guard data.count == 4, data[1] <= 1,
                              let report = try? parser.parse(data, timestamp: mach_absolute_time())
                        else { return peer.close() }
                        eventHandler?(.report(report))
                    } closed: { [weak self, weak peer] in
                        guard let self, let peer, simulator === peer else { return }
                        simulator = nil
                        continuousFeedbackIsPlaying = false
                        resetSteppedHapticPlayback()
                        eventHandler?(.disconnected)
                    }
                    guard peer.send(Data(Self.rotationReport)) else { return }
                    eventHandler?(.connected(.init(
                        manufacturer: "Dial", product: "Dial Simulator", serialNumber: "DIAL-SIMULATOR"
                    )))
                }
                isRunning = true
            } catch {
                eventHandler?(.failure(.init(operation: .openManager, code: Int32((error as NSError).code))))
            }
        }
    #endif

    func start() {
        queue.async { [weak self] in
            guard let self else { return }
            if manager == nil {
                startOnQueue()
            } else if !isRunning {
                restartAfterCancellation = true
            }
        }
    }

    func stop() {
        queue.async { [self] in
            restartAfterCancellation = false
            stopOnQueue()
        }
    }

    func restart() {
        queue.async { [weak self] in self?.restartOnQueue() }
    }

    private func restartOnQueue() {
        restartAfterCancellation = true
        if isRunning { stopOnQueue() }
        if manager == nil {
            restartAfterCancellation = false
            startOnQueue()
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
        #if DEBUG
            if let simulatorURL { return startSimulator(at: simulatorURL) }
        #endif

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(0))
        self.manager = manager
        isRunning = true

        var matching: [String: Any] = [
            kIOHIDVendorIDKey: Self.vendorID,
            kIOHIDProductIDKey: Self.productID
        ]
        if let serialNumber { matching[kIOHIDSerialNumberKey] = serialNumber }
        let context = Unmanaged.passUnretained(self).toOpaque()

        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, deviceMatchedCallback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, deviceRemovedCallback, context)
        IOHIDManagerRegisterInputReportWithTimeStampCallback(manager, inputReportCallback, context)
        IOHIDManagerSetDispatchQueue(manager, queue)
        // IOKit borrows the callback context until cancellation. Break this retain cycle only here.
        IOHIDManagerSetCancelHandler(manager) { [self] in
            device = nil
            resetSteppedHapticPlayback()
            continuousFeedbackIsPlaying = false
            self.manager = nil
            eventHandler?(.disconnected)
            if restartAfterCancellation {
                restartAfterCancellation = false
                startOnQueue()
            }
        }

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        resetSteppedHapticPlayback()
        if result != kIOReturnSuccess {
            isRunning = false
            eventHandler?(.failure(.init(operation: .openManager, code: result)))
            IOHIDManagerCancel(manager)
        }
        // A cancelled but still inactive manager cannot deliver its cancellation handler.
        IOHIDManagerActivate(manager)
    }

    private func stopOnQueue() {
        dispatchPrecondition(condition: .onQueue(queue))
        #if DEBUG
            if listener != nil {
                isRunning = false
                listener = nil
                simulator?.close()
                return
            }
        #endif
        guard isRunning, let manager else { return }

        isRunning = false
        resetSteppedHapticPlayback()
        stopContinuousFeedbackOnQueue()
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        IOHIDManagerCancel(manager)
    }

    fileprivate func didMatch(_ device: IOHIDDevice, result: IOReturn) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard isRunning else { return }
        guard result == kIOReturnSuccess else {
            eventHandler?(.failure(.init(operation: .openManager, code: result)))
            return
        }

        self.device = device
        guard send(Self.rotationReport, type: kIOHIDReportTypeFeature, operation: .featureReport) else {
            self.device = nil
            return
        }
        eventHandler?(.connected(identity(for: device)))
    }

    fileprivate func didRemove(_ device: IOHIDDevice) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let currentDevice = self.device, CFEqual(currentDevice, device) else { return }

        self.device = nil
        resetSteppedHapticPlayback()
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
        guard isRunning, device != nil, result == kIOReturnSuccess, length > 0 else { return }
        let data = Data(bytes: report, count: length)
        guard let parsed = try? parser.parse(data, reportID: reportID, timestamp: timestamp) else { return }
        eventHandler?(.report(parsed))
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
        guard !continuousFeedbackIsPlaying else { return }
        #if DEBUG
            guard device != nil || simulator != nil else { return }
        #else
            guard device != nil else { return }
        #endif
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

    /// Hardware detents also quantize input. Keep one report unit per degree and pulse on software steps.
    static let rotationReport: [UInt8] = [0x01, 0x68, 0x01, 0x00, HapticsMode.none.rawValue, 0x00, 0x00, 0x00]

    static func outputReport(mode: HapticsMode, repetitions: UInt8) -> [UInt8] {
        [0x01, repetitions - 1, mode.rawValue, 0x00, 0x00]
    }

    @discardableResult
    private func send(
        _ report: [UInt8],
        type: IOHIDReportType,
        operation: HIDFailure.Operation
    ) -> Bool {
        #if DEBUG
            if let simulator { return simulator.send(Data(report)) }
        #endif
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
