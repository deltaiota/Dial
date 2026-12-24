import Foundation
import IOKit.hid
import OSLog

final class HIDDeviceManager: @unchecked Sendable {
    enum Event {
        case sessionBegan(UInt64)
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

    #if DEBUG
        static let inspectionResolution: SurfaceDialReport.Resolution? = {
            let arguments = CommandLine.arguments
            guard let index = arguments.firstIndex(of: "--dial-inspect-resolution"),
                  let value = arguments.dropFirst(index + 1).first, let units = Int(value)
            else { return nil }
            return SurfaceDialReport.Resolution(rawValue: units)
        }()
    #endif

    private static var initialPolicy: HIDResolutionPolicy {
        #if DEBUG
            HIDResolutionPolicy(fixed: inspectionResolution)
        #else
            HIDResolutionPolicy()
        #endif
    }

    var eventHandler: (@Sendable (Event) -> Void)?

    private let queue = DispatchQueue(label: "d.iota.Dial.hid", qos: .userInteractive)
    private let lifecycleLock = NSLock()
    private var nextSessionID: UInt64 = 0
    private var resolutionPolicy = HIDDeviceManager.initialPolicy
    private var parser = SurfaceDialReportParser()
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
    private var rotationCheck: DispatchWorkItem?
    private var pressWatchdog: PressedReportWatchdog?
    #if DEBUG
        private var motionSample = HIDMotionSample()
        private var inputCount = 0
        private var rotationCount = 0
        private var rotationTenths = 0
        private var lastInputLog: ContinuousClock.Instant?
    #endif

    #if DEBUG
        private var simulatorURL: URL?
        private var listener: DialSimulatorIPC.Listener?
        private var simulator: DialSimulatorIPC?

        func setSimulatorEndpoint(_ url: URL?) {
            queue.async { [weak self] in self?.simulatorURL = url }
        }

        private func startSimulator(at url: URL) {
            do {
                let parser = SurfaceDialReportParser(resolution: .tenths)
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
                        guard data.count == 4 || data.count == 9, data[1] <= 3,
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

    @discardableResult
    func start() -> UInt64 {
        let sessionID = reserveSessionID()
        queue.async { [weak self] in
            guard let self else { return }
            eventHandler?(.sessionBegan(sessionID))
            if manager == nil {
                startOnQueue()
            } else if !isRunning {
                restartAfterCancellation = true
            }
        }
        return sessionID
    }

    func stop() {
        queue.async { [self] in
            restartAfterCancellation = false
            stopOnQueue()
        }
    }

    @discardableResult
    func restart() -> UInt64 {
        let sessionID = reserveSessionID()
        queue.async { [weak self] in
            guard let self else { return }
            eventHandler?(.sessionBegan(sessionID))
            recovery = HIDRecovery()
            restartOnQueue()
        }
        return sessionID
    }

    private func reserveSessionID() -> UInt64 {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        nextSessionID &+= 1
        return nextSessionID
    }

    private func restartOnQueue() {
        restartAfterCancellation = true
        if isRunning { stopOnQueue() }
        if manager == nil {
            restartAfterCancellation = false
            startOnQueue()
        }
    }

    func setMenuActive(_ active: Bool) {
        queue.async { [weak self] in
            guard let self, isRunning, device != nil else { return }
            resolutionPolicy.setMenuActive(active)
            flushResolution()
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
        cancelRotationCheck()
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
        parser.resolution = resolutionPolicy.target
        submit(.configure(resolutionPolicy.target), to: device)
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
        cancelRotationCheck()
        rotationStream = RotationStreamHealth()
        resolutionPolicy = Self.initialPolicy
        #if DEBUG
            finishSample(reason: "disconnected", at: .now)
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
            if let reason = motionSample.boundary(before: parsed, at: now) {
                finishSample(reason: reason, at: now)
            }
            motionSample.record(parsed, at: now)
            if motionSample.touchEnded { finishSample(reason: "touch-cleared", at: now) }
        #endif
        let delayed = parsed.isDelayed(at: mach_absolute_time())
        resolutionPolicy.record(parsed, delayed: delayed)
        rotationStream.record(parsed, at: now, delayed: delayed)
        checkRotation(at: now)
        flushResolution()
    }

    #if DEBUG
        private func finishSample(reason: String, at now: ContinuousClock.Instant) {
            guard !motionSample.isEmpty else { return }
            logger.notice("Dial sample: end=\(reason, privacy: .public) \(self.motionSample.summary(at: now), privacy: .public)")
            motionSample = HIDMotionSample()
        }
    #endif

    private func cancelRotationCheck() {
        rotationCheck?.cancel()
        rotationCheck = nil
    }

    private func checkRotation(at now: ContinuousClock.Instant) {
        guard let deadline = rotationStream.deadline else {
            if rotationCheck != nil { cancelRotationCheck() }
            return
        }
        guard isRunning, let device else { return }
        if deadline > now {
            // A released Dial may never send another frame. Don't depend on one to finish recovery.
            guard rotationCheck == nil else { return }
            let check = DispatchWorkItem { [weak self] in
                self?.rotationCheck = nil
                self?.checkRotation(at: .now)
            }
            rotationCheck = check
            let remaining = (deadline - now).components
            queue.asyncAfter(deadline: .now() + Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18, execute: check)
            return
        }
        guard pendingWrite == nil, let reason = rotationStream.takeRecovery(at: now) else { return }
        cancelRotationCheck()
        #if DEBUG
            finishSample(reason: reason.rawValue, at: now)
        #endif
        logger.notice("Cycling Dial resolution: \(reason.rawValue, privacy: .public)")
        submit(.resetResolution(parser.resolution == .degrees ? .twoDegrees : .degrees), to: device)
    }

    /// Reconcile the latest target after each write, including a release during an in-flight shift.
    private func flushResolution() {
        let target = resolutionPolicy.target
        guard target != parser.resolution, pendingWrite == nil, let device else { return }
        submit(.adjustResolution(target), to: device)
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
        #if DEBUG
            motionSample.recordFeedback(at: .now)
        #endif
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
        case let .resetResolution(temporary):
            // Even a timed-out write may have reached the device. Always restore the live scale.
            if result == kIOReturnSuccess { parser.resolution = temporary }
            submit(.restoreResolution(resolutionPolicy.target), to: device)
            return
        case let .adjustResolution(resolution):
            guard result == kIOReturnSuccess else {
                // The device might have accepted a timed-out write. Reassert a known scale once.
                logger.error("Adaptive resolution failed: \(result); restoring normal scale")
                resolutionPolicy.suspendUntilReconnect()
                submit(.restoreResolution(resolutionPolicy.target), to: device)
                return
            }
            parser.resolution = resolution
            #if DEBUG
                logger.notice("Dial menu resolution: \(resolution.rawValue, privacy: .public) units/turn")
            #endif
        case let .configure(resolution), let .restoreResolution(resolution):
            guard result == kIOReturnSuccess else {
                clearDevice()
                handleFailure(.featureReport, result)
                return
            }
            parser.resolution = resolution
            logger.notice("Surface Dial configured: \(resolution.rawValue, privacy: .public) units/turn")
            if case .configure = write.request { eventHandler?(.connected(identity(for: device))) }
        }
        if isRunning {
            checkRotation(at: .now)
            flushResolution()
            flushFeedback()
        }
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

struct RotationStreamHealth {
    enum Reason: String {
        case stoppedSweep, rapidZeroes, repeatedEmptyHolds, releasedAfterStall
    }

    private var lastRotation: ContinuousClock.Instant?
    private var lastRefresh: ContinuousClock.Instant?
    private var sweepTenths = 0
    private var displacementTenths = 0
    private var armed = false
    private var zeroStart: ContinuousClock.Instant?
    private var zeroes = 0
    private var holdStart: ContinuousClock.Instant?
    private var previousEmptyHold: ContinuousClock.Instant?
    private var recoveredWithoutMotion = false
    private var stalledDuringPress = false
    private var pressed = false
    private var pending: (reason: Reason, deadline: ContinuousClock.Instant)?

    var deadline: ContinuousClock.Instant? { pending?.deadline }

    mutating func record(_ report: SurfaceDialReport, at now: ContinuousClock.Instant, delayed: Bool) {
        pressed = report.buttonState == .pressed
        if report.rotationDelta != 0 {
            if !pressed { stalledDuringPress = false }
            if !pressed || lastRotation.map({ now - $0 > .milliseconds(250) }) ?? true {
                sweepTenths = 0
                displacementTenths = 0
                armed = false
            }
            if report.buttonState == .pressed {
                sweepTenths += abs(report.rotationTenths)
                displacementTenths += report.rotationTenths
                if delayed || sweepTenths >= 1800 { armed = true }
            }
            lastRotation = now
            holdStart = nil
            previousEmptyHold = nil
            recoveredWithoutMotion = false
            zeroStart = nil
            zeroes = 0
            pending = nil
            return
        }

        guard !delayed else { return }
        // After a recovered sweep, release can be the last packet before the encoder stops.
        // Give a free turn time to cancel this one-shot check without ever polling an idle Dial.
        if stalledDuringPress, !pressed {
            stalledDuringPress = false
            if !recoveredWithoutMotion, pending == nil, let lastRefresh {
                pending = (.releasedAfterStall, max(now + .seconds(1), lastRefresh + .seconds(2)))
            }
        }
        guard !recoveredWithoutMotion, pending == nil else { return }
        // A held button alone is ambiguous. Two distinct holds without even a fractional turn
        // provide a recovery gesture when the only remaining input is the button.
        if pressed {
            if holdStart == nil { holdStart = now }
            if let holdStart, let previousEmptyHold, now - previousEmptyHold <= .seconds(60), now - holdStart >= .seconds(1) {
                pending = (.repeatedEmptyHolds, now)
                return
            }
        } else {
            if let holdStart, now - holdStart >= .seconds(1) { previousEmptyHold = now }
            holdStart = nil
        }

        if zeroStart == nil { zeroStart = now }
        zeroes += 1
        guard zeroes >= 12, let zeroStart else { return }
        // A held button idles at 20 Hz. Rotation-rate zeroes can arrive with either button state.
        let rapid = now - zeroStart <= .milliseconds(200)
        guard rapid || armed else {
            self.zeroStart = nil
            zeroes = 0
            return
        }
        let fullSweep = rapid && abs(displacementTenths) >= 3000
        let grace: Duration = fullSweep ? .zero : .milliseconds(rapid ? 500 : 1000)
        let cooldown: Duration = fullSweep ? .seconds(1) : .seconds(2)
        let earliest = lastRefresh.map { $0 + cooldown } ?? now
        pending = (rapid ? .rapidZeroes : .stoppedSweep, max((lastRotation ?? zeroStart) + grace, earliest))
    }

    mutating func takeRecovery(at now: ContinuousClock.Instant) -> Reason? {
        guard let pending, now >= pending.deadline else { return nil }
        let armRelease = pressed && pending.reason == .rapidZeroes
        self = Self()
        stalledDuringPress = armRelease
        lastRefresh = now
        recoveredWithoutMotion = true
        return pending.reason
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
