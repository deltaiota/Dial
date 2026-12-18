import Foundation
import IOKit.hid
import OSLog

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
    private var parser = SurfaceDialReportParser(resolution: .tenths)
    private let serialNumber: String?

    init(serialNumber: String? = nil) {
        self.serialNumber = serialNumber
    }

    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var isRunning = false
    private var restartAfterCancellation = false
    private let logger = Logger(subsystem: "d.iota.Dial", category: "HID")
    private var feedback = HapticPlayback()
    private var pendingWrite: HIDReportWrite?
    private let submissionQueue = DispatchQueue(label: "d.iota.Dial.hid.writes", qos: .userInitiated)
    private var recovery = HIDRecovery()
    private var rotationStream = RotationStreamHealth()
    private var pressWatchdog: PressedReportWatchdog?
    #if DEBUG
        private var pressedSweep = PressedSweepSample()
        private var inputCount = 0
        private var rotationCount = 0
        private var rotationTenths = 0
        private var lastInputLog: ContinuousClock.Instant?
    #endif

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
                            stopFeedback()
                            feedback = HapticPlayback()
                            eventHandler?(.simulatorCancelled)
                            return
                        }
                        guard data.count == 4, data[1] <= 1,
                              let report = try? parser.parse(data, timestamp: mach_absolute_time())
                        else { return peer.close() }
                        deliver(report)
                    } closed: { [weak self, weak peer] in
                        guard let self, let peer, simulator === peer else { return }
                        simulator = nil
                        feedback = HapticPlayback()
                        eventHandler?(.disconnected)
                    }
                    guard peer.send(Data(HapticPlayback.configuration)) else { return }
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
        queue.async { [weak self] in
            guard let self else { return }
            recovery = HIDRecovery()
            restartOnQueue()
        }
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
        queue.async { [weak self] in
            guard let self, isRunning else { return }
            feedback.click(repetitions, at: .now)
            flushFeedback()
        }
    }

    func startContinuousFeedback() {
        queue.async { [weak self] in
            guard let self, isRunning else { return }
            feedback.start()
            flushFeedback()
        }
    }

    func stopContinuousFeedback() {
        queue.async { [weak self] in
            self?.stopFeedback()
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
            let notify = device != nil || restartAfterCancellation
            clearDevice()
            self.manager = nil
            if notify { eventHandler?(.disconnected) }
            if restartAfterCancellation {
                restartAfterCancellation = false
                startOnQueue()
            }
        }

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        if result != kIOReturnSuccess {
            isRunning = false
            handleFailure(.openManager, result)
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

        pressWatchdog = nil
        stopFeedback()
        isRunning = false
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        IOHIDManagerCancel(manager)
    }

    fileprivate func didMatch(_ device: IOHIDDevice, result: IOReturn) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard isRunning, self.device == nil else { return }
        guard result == kIOReturnSuccess else { return handleFailure(.openManager, result) }
        self.device = device
        if stringProperty(kIOHIDTransportKey, on: device) == "Bluetooth Low Energy" {
            pressWatchdog = PressedReportWatchdog(queue: queue) { [weak self] in
                guard let self, isRunning else { return }
                logger.error("Pressed Dial stopped sending reports; reopening HID input")
                restartOnQueue()
            }
        }
        submit(.configure, to: device)
    }

    fileprivate func didRemove(_ device: IOHIDDevice) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let currentDevice = self.device, CFEqual(currentDevice, device) else { return }

        logger.notice("Surface Dial removed")
        clearDevice()
        eventHandler?(.disconnected)
    }

    private func clearDevice() {
        pressWatchdog = nil
        device = nil
        pendingWrite = nil
        feedback = HapticPlayback()
        rotationStream = RotationStreamHealth()
        parser.resolution = .tenths
        #if DEBUG
            pressedSweep = PressedSweepSample()
            inputCount = 0
            rotationCount = 0
            rotationTenths = 0
            lastInputLog = nil
        #endif
    }

    fileprivate func didReceiveReport(
        sender: UnsafeMutableRawPointer?,
        result: IOReturn,
        reportID: UInt32,
        report: UnsafeMutablePointer<UInt8>,
        length: CFIndex,
        timestamp: UInt64
    ) {
        guard isRunning, let device, sender == Unmanaged.passUnretained(device).toOpaque() else { return }
        guard result == kIOReturnSuccess else { return handleFailure(.inputReport, result) }
        guard reportID == 1 else { return }
        guard length >= 3, let parsed = try? parser.parse(Data(bytes: report, count: length), reportID: reportID, timestamp: timestamp) else {
            logger.error("Malformed Dial input: length=\(length)")
            return
        }
        recovery.receivedInput()
        pressWatchdog?.receive(parsed.buttonState)
        deliver(parsed)
        let now = ContinuousClock.now
        #if DEBUG
            pressedSweep.record(parsed, at: now)
        #endif
        if rotationStream.shouldReconfigure(parsed, at: now, delayed: parsed.isDelayed(at: mach_absolute_time()), canWrite: pendingWrite == nil) {
            #if DEBUG
                logger.notice("Pressed sweep: \(self.pressedSweep.summary(at: now), privacy: .public)")
                pressedSweep = PressedSweepSample()
            #endif
            logger.notice("Cycling Dial resolution after a stalled rotation stream")
            submit(.resetResolution, to: device)
        }
    }

    private func deliver(_ report: SurfaceDialReport) {
        eventHandler?(.report(report))
        let now = ContinuousClock.now
        if report.rotationDelta != 0, !report.isDelayed(at: mach_absolute_time()) {
            feedback.rotation(at: now)
            flushFeedback()
        }
        #if DEBUG
            inputCount += 1
            if report.rotationDelta != 0 { rotationCount += 1 }
            rotationTenths += report.rotationTenths
            if lastInputLog.map({ now - $0 >= .seconds(1) }) ?? true {
                logger.notice("Dial input: reports=\(self.inputCount) rotations=\(self.rotationCount) tenths=\(self.rotationTenths) pressed=\(report.buttonState == .pressed) delayed=\(report.isDelayed(at: mach_absolute_time()))")
                lastInputLog = now
            }
        #endif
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

    private func stopFeedback() {
        feedback.stop()
        flushFeedback()
    }

    private func flushFeedback() {
        guard pendingWrite == nil, let command = feedback.take(at: .now) else { return }
        #if DEBUG
            if let simulator {
                _ = simulator.send(Data(command.bytes))
                return
            }
        #endif
        guard let device else {
            feedback = HapticPlayback()
            return
        }
        submit(.feedback(command), to: device)
    }

    private func submit(_ request: HIDReportWrite.Request, to device: IOHIDDevice) {
        let write = HIDReportWrite(device: device, request: request)
        pendingWrite = write
        recovery.beganWrite()
        submissionQueue.async { [weak self, weak write] in
            guard let write else { return }
            let result = write.submit()
            self?.queue.async { [weak self] in self?.didWrite(write, result: result) }
        }
        // The BLE driver's synchronous timeout can exceed the lifetime of this connection.
        queue.asyncAfter(deadline: .now() + .seconds(1)) { [weak self, weak write] in
            guard let self, let write, pendingWrite === write else { return }
            didWrite(write, result: kIOReturnTimeout)
        }
    }

    private func didWrite(_ write: HIDReportWrite, result: IOReturn) {
        guard isRunning, pendingWrite === write, let device else { return }
        pendingWrite = nil
        switch write.request {
        case let .feedback(command):
            if result != kIOReturnSuccess {
                feedback.failed(command, at: .now)
                handleFailure(.outputReport, result)
            }
            #if DEBUG
                if result == kIOReturnSuccess {
                    logger.notice("Dial feedback: \(String(describing: command), privacy: .public)")
                }
            #endif
        case .resetResolution:
            // Even a timed-out write may have reached the device. Always restore the live scale.
            if result == kIOReturnSuccess { parser.resolution = .degrees }
            submit(.restoreResolution, to: device)
            return
        case .configure, .restoreResolution:
            guard result == kIOReturnSuccess else {
                clearDevice()
                handleFailure(.featureReport, result)
                return
            }
            parser.resolution = .tenths
            logger.notice("Surface Dial configured: 3600 units/turn")
            if case .configure = write.request { eventHandler?(.connected(identity(for: device))) }
        }
        if isRunning { flushFeedback() }
    }

    private func handleFailure(_ operation: HIDFailure.Operation, _ code: IOReturn) {
        logger.error("Dial \(operation.rawValue, privacy: .public) failed: \(code)")
        let failure = HIDFailure(operation: operation, code: code)
        switch recovery.action(for: failure) {
        case .restart: restartOnQueue()
        case .fail: eventHandler?(.failure(failure))
        case .keepInput: break
        }
    }
}

/// The BLE Dial reports a held button every 50 ms, even at rest. An idle, released Dial is silent.
final class PressedReportWatchdog: @unchecked Sendable {
    private let queue: DispatchQueue
    private let timeout: DispatchTimeInterval
    private let expired: @Sendable () -> Void
    private var deadline: DispatchTime?
    private var scheduled = false

    init(queue: DispatchQueue, timeout: DispatchTimeInterval = .milliseconds(500), expired: @escaping @Sendable () -> Void) {
        self.queue = queue
        self.timeout = timeout
        self.expired = expired
    }

    func receive(_ state: SurfaceDialReport.ButtonState) {
        dispatchPrecondition(condition: .onQueue(queue))
        deadline = state == .pressed ? .now() + timeout : nil
        if !scheduled { scheduleCheck() }
    }

    private func scheduleCheck() {
        guard let deadline else { return }
        scheduled = true
        queue.asyncAfter(deadline: deadline) { [weak self] in
            guard let self else { return }
            scheduled = false
            guard let deadline = self.deadline else { return }
            if deadline > .now() { return scheduleCheck() }
            self.deadline = nil
            expired()
        }
    }
}

#if DEBUG
    struct PressedSweepSample {
        private var first: ContinuousClock.Instant?
        private var last: ContinuousClock.Instant?
        private var frames = 0
        private var trailingZeroes = 0
        private var tenths = 0

        mutating func record(_ report: SurfaceDialReport, at now: ContinuousClock.Instant) {
            guard report.buttonState == .pressed else {
                if first != nil { self = Self() }
                return
            }
            if report.rotationDelta != 0 {
                if first == nil { first = now }
                last = now
                tenths += report.rotationTenths
                trailingZeroes = 0
            } else if first != nil {
                trailingZeroes += 1
            }
            if first != nil { frames += 1 }
        }

        func summary(at now: ContinuousClock.Instant) -> String {
            guard let first, let last else { return "no motion since release" }
            return "motion=\(last - first) tenths=\(tenths) frames=\(frames - trailingZeroes) zeroes=\(trailingZeroes) silence=\(now - last)"
        }
    }
#endif

/// A stationary press sends zeroes at 20 Hz. Only rearm after a stall or a sustained pressed sweep.
struct RotationStreamHealth {
    private var armed = false
    private var sweepTenths = 0
    private var displacementTenths = 0
    private var lastRotation: ContinuousClock.Instant?
    private var zeroes = 0
    private var fastZeroBurst = false
    private var lastRefresh: ContinuousClock.Instant?

    mutating func shouldReconfigure(
        _ report: SurfaceDialReport, at now: ContinuousClock.Instant, delayed: Bool, canWrite: Bool
    ) -> Bool {
        if report.buttonState == .released {
            displacementTenths = 0
            if report.rotationDelta != 0 || !armed {
                armed = false
                sweepTenths = 0
                lastRotation = nil
            }
            fastZeroBurst = false
            zeroes = 0
            return false
        }
        if delayed { armed = true }
        if report.rotationDelta != 0 {
            // Rate can drop markedly before the last nonzero report. Don't split a turn at a wall-clock boundary.
            if let lastRotation, now - lastRotation > .milliseconds(250) {
                sweepTenths = 0
                displacementTenths = 0
                armed = delayed
            }
            sweepTenths += abs(report.rotationTenths)
            displacementTenths += report.rotationTenths
            if sweepTenths >= 1800 { armed = true }
            lastRotation = now
            fastZeroBurst = false
            zeroes = 0
            return false
        }
        guard let lastRotation, !delayed else { return false }
        zeroes += 1
        guard zeroes >= 12 else { return false }
        // A stationary press produces four reports in 200 ms, not a burst of rotation-rate zeroes.
        let elapsed = now - lastRotation
        if elapsed <= .milliseconds(200) { fastZeroBurst = true }
        guard canWrite, fastZeroBurst || armed else { return false }
        // Near a full pressed turn, the encoder can abruptly go silent while reports continue at ~180 Hz.
        let stalledSweep = fastZeroBurst && abs(displacementTenths) >= 3000
        if !stalledSweep, elapsed < .milliseconds(fastZeroBurst ? 500 : 1000) { return false }
        if let lastRefresh, now - lastRefresh < .milliseconds(stalledSweep ? 1000 : 2000) { return false }
        self = Self()
        lastRefresh = now
        return true
    }
}

struct HIDRecovery {
    enum Action { case restart, fail, keepInput }
    private var attempted = false
    private var receivedInputDuringWrite = false

    mutating func beganWrite() { receivedInputDuringWrite = false }

    mutating func receivedInput() {
        receivedInputDuringWrite = true
        attempted = false
    }

    mutating func action(for failure: HIDDeviceManager.HIDFailure) -> Action {
        let output = failure.operation == .outputReport
        let stale = switch failure.code {
        case kIOReturnNoDevice, kIOReturnNotAttached, kIOReturnNotOpen, kIOReturnOffline: true
        case kIOReturnTimeout, kIOReturnNotResponding: !output || !receivedInputDuringWrite
        default: false
        }
        // Only a real input report rearms recovery, not another successful open.
        if !attempted, stale || failure.operation == .inputReport {
            attempted = true
            return .restart
        }
        return output ? .keepInput : .fail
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
    sender,
    _,
    reportID,
    report,
    length,
    timestamp in
    guard let context else { return }
    Unmanaged<HIDDeviceManager>.fromOpaque(context).takeUnretainedValue().didReceiveReport(
        sender: sender,
        result: result,
        reportID: reportID,
        report: report,
        length: length,
        timestamp: timestamp
    )
}
