import CoreAudio
import Foundation

@MainActor
final class DialGestureRecognizer {
    nonisolated static let defaultMenuSensitivity = 1.2

    struct Configuration {
        var pressHoldDelay: Duration = .milliseconds(250)
        var doubleClickInterval: Duration = .milliseconds(300)
        var clickRotationTolerance = 5
        var releasedRotationDelay: Duration = .milliseconds(24)
        var velocityResetDelay: Duration = .milliseconds(250)
        var rotationInputMode: DialRotationInputMode = .continuous
        var menuIdleDelay: Duration = .seconds(10)
    }

    var handler: ((DialInteraction) -> Void)?
    private var buttonChangeHandler: ((Bool) -> Void)?
    var buttonChanged: ((Bool) -> Void)? {
        get {
            guard buttonChangeHandler != nil else { return nil }
            return { [weak self] in self?.notifyButtonChanged($0) }
        }
        set { buttonChangeHandler = newValue }
    }

    var repeatCommand: (() -> Bool)?
    var menuActionCountProvider: (() -> Int)?
    var menuSensitivityProvider: (() -> Double)?
    var menuProgress: ((Double) -> Void)?
    var pressedModeProvider: ((_ followsTap: Bool) -> DialRotationInputMode)?
    var configurationProvider: (() -> Configuration)?

    private enum Press {
        case up, down, armed, second, turning(followsTap: Bool)

        var isTurning: Bool {
            if case .turning = self { return true }
            return false
        }
    }

    private let baseConfiguration: Configuration
    private var press = Press.up
    private var buttonIsDown = false
    private var waitingForRelease = false
    private var holdTask: Task<Void, Never>?
    private var clickTask: Task<Void, Never>?
    private var rotationTask: Task<Void, Never>?
    private var menuIdleTask: Task<Void, Never>?
    private var menuDeadline = ContinuousClock.now
    private var downAt: UInt64 = 0
    private var tapAt: UInt64?
    private var pressedTenths = 0
    private var residualTenths = 0
    private var pendingDegrees = 0
    private var pendingVelocity = 0.0
    private var speed = RotationSpeed()
    private(set) var menuIsActive = false
    private var menuPressMoved = false
    private var menuTenths = 0
    private var menuSteps = 0
    private var menuStepsPerTurn = 0.0

    init(configuration: Configuration = .init()) {
        self.baseConfiguration = configuration
    }

    var isPressed: Bool {
        if case .up = press { return false }
        return true
    }

    private var configuration: Configuration { configurationProvider?() ?? baseConfiguration }

    func process(_ report: SurfaceDialReport) {
        let down = report.buttonState == .pressed
        if waitingForRelease {
            waitingForRelease = down
            return
        }
        let time = report.timestamp == 0 ? mach_absolute_time() : report.timestamp
        if let tapAt, elapsed(from: tapAt, to: time) > configuration.doubleClickInterval {
            openPendingMenu(expectedTapAt: tapAt)
        }
        guard down != isPressed || report.rotationDelta != 0 else { return }
        if down, !isPressed {
            beginPress(at: time)
        }
        // A packet can contain the final movement and release together. Resolve motion first.
        if isPressed {
            if report.rotationDelta != 0 { pressedMotion(report.rotationTenths, at: time) }
            if !down {
                notifyButtonChanged(false)
                endPress(at: time)
            }
        } else if menuIsActive {
            updateMenu(report.rotationTenths)
        } else {
            releasedMotion(report.rotationTenths, at: time)
        }
    }

    func discardPendingInput() {
        if isPressed || menuIsActive {
            let wasDown = isPressed
            cancel()
            waitingForRelease = wasDown
        } else {
            cancelPendingClick()
            resetMotion()
        }
    }

    func cancel() {
        waitingForRelease = false
        if isPressed { notifyButtonChanged(false) }
        cancelHold()
        cancelPendingClick()
        resetMotion()
        if !menuIsActive, case let .turning(followsTap) = press {
            handler?(.pressingChanged(isPressed: false, followsClick: followsTap))
        }
        endMenu()
        press = .up
        handler?(.cancelled)
    }

    #if DEBUG
        func finishReplay() async {
            await rotationTask?.value
            await clickTask?.value
        }
    #endif

    private func elapsed(from start: UInt64, to end: UInt64) -> Duration {
        .nanoseconds(AudioConvertHostTimeToNanos(end >= start ? end - start : 0))
    }

    private func notifyButtonChanged(_ isDown: Bool) {
        guard buttonIsDown != isDown else { return }
        buttonIsDown = isDown
        buttonChangeHandler?(isDown)
    }

    private func beginPress(at time: UInt64) {
        let config = configuration
        let second = tapAt.map { elapsed(from: $0, to: time) <= config.doubleClickInterval } ?? false
        notifyButtonChanged(true)
        cancelPendingClick()
        let jitter = pendingDegrees * 10 + residualTenths
        resetMotion()
        pressedTenths = jitter
        downAt = time
        if menuIsActive {
            stopMenuTimer()
            menuPressMoved = false
        } else if second {
            press = .second
            return
        }
        press = .down
        holdTask = Task { [weak self] in
            do { try await Task.sleep(for: config.pressHoldDelay) } catch { return }
            guard let self, !Task.isCancelled, case .down = press else { return }
            armHold()
        }
    }

    private func armHold() {
        press = .armed
        handler?(menuIsActive ? .menuDismissArmed : .holdArmed)
    }

    private func endPress(at time: UInt64) {
        cancelHold()
        // Bluetooth can deliver both edges before the hold timer runs.
        if case .down = press, elapsed(from: downAt, to: time) >= configuration.pressHoldDelay { armHold() }
        if menuIsActive {
            let armed = if case .armed = press { true } else { false }
            press = .up
            resetMotion()
            if !armed, menuPressMoved {
                refreshMenuTimer()
                return
            }
            if !armed, repeatCommand?() == true {
                handler?(.menuCommitted)
                refreshMenuTimer()
                return
            }
            endMenu()
            handler?(armed ? .menuDismissed : .menuCommitted)
            return
        }
        let completed = press
        press = .up
        resetMotion()
        switch completed {
        case .up: return
        case .down:
            schedulePendingClick(at: time)
        case .armed:
            handler?(.click)
        case .second:
            handler?(.previousAction)
        case let .turning(followsTap):
            handler?(.pressingChanged(isPressed: false, followsClick: followsTap))
            handler?(.interactionEnded)
        }
    }

    private func pressedMotion(_ tenths: Int, at time: UInt64) {
        pressedTenths += tenths
        if menuIsActive {
            // Movement can veto a tap, never a deliberate hold to dismiss.
            if !menuPressMoved, abs(pressedTenths) > max(0, baseConfiguration.clickRotationTolerance) * 10 {
                menuPressMoved = true
            }
            return
        }
        if !press.isTurning {
            let tolerance = max(0, configuration.clickRotationTolerance) * 10
            guard abs(pressedTenths) > tolerance else { return }
            let followsTap = if case .second = press { true } else { false }
            cancelHold()
            press = .turning(followsTap: followsTap)
            let mode = pressedModeProvider?(followsTap) ?? configuration.rotationInputMode
            if mode == .continuous { pressedTenths -= pressedTenths.signum() * tolerance }
            handler?(.pressingChanged(isPressed: true, followsClick: followsTap))
        }
        let delta = pressedTenths / 10
        pressedTenths %= 10
        guard delta != 0 else { return }
        let velocity = speed.sample(delta, at: time, resetAfter: baseConfiguration.velocityResetDelay)
        handler?(.pressRotation(delta: delta, velocity: velocity))
    }

    private func releasedMotion(_ tenths: Int, at time: UInt64) {
        residualTenths += tenths
        let delta = residualTenths / 10
        residualTenths %= 10
        guard delta != 0 else { return }
        pendingVelocity = speed.sample(delta, at: time, resetAfter: baseConfiguration.velocityResetDelay)
        pendingDegrees += delta
        // Only the onset may be button-down jitter. Don't batch an established turn.
        if (speed.isContinuous && rotationTask == nil) || abs(pendingDegrees) > max(0, baseConfiguration.clickRotationTolerance) {
            flushFreeTurn()
        } else if rotationTask == nil {
            let delay = baseConfiguration.releasedRotationDelay
            rotationTask = Task { [weak self] in
                do { try await Task.sleep(for: delay) } catch { return }
                guard !Task.isCancelled else { return }
                self?.flushFreeTurn()
            }
        }
    }

    private func flushFreeTurn() {
        rotationTask?.cancel()
        rotationTask = nil
        guard pendingDegrees != 0 else { return }
        if let tapAt, openPendingMenu(expectedTapAt: tapAt) { return }
        let delta = pendingDegrees
        pendingDegrees = 0
        handler?(.rotation(delta: delta, velocity: pendingVelocity))
    }

    private func schedulePendingClick(at time: UInt64) {
        cancelPendingClick()
        tapAt = time
        let delay = configuration.doubleClickInterval
        clickTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, !Task.isCancelled, tapAt == time else { return }
            clickTask = nil
            openPendingMenu(expectedTapAt: time)
        }
    }

    @discardableResult
    private func openPendingMenu(expectedTapAt: UInt64) -> Bool {
        guard tapAt == expectedTapAt else { return false }
        tapAt = nil
        clickTask?.cancel()
        clickTask = nil
        guard (menuActionCountProvider?() ?? 1) > 0 else { return false }
        let initialTenths = pendingDegrees * 10 + residualTenths
        pendingDegrees = 0
        residualTenths = 0
        rotationTask?.cancel()
        rotationTask = nil
        menuIsActive = true
        handler?(.menuBegan)
        resetMenuSteps()
        refreshMenuTimer()
        if initialTenths != 0 { updateMenu(initialTenths) }
        return true
    }

    private func cancelPendingClick() {
        clickTask?.cancel()
        clickTask = nil
        tapAt = nil
    }

    private func resetMotion() {
        rotationTask?.cancel()
        rotationTask = nil
        pendingDegrees = 0
        pressedTenths = 0
        residualTenths = 0
        speed = RotationSpeed()
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
    }

    private func resetMenuSteps() {
        menuTenths = 0
        menuSteps = 0
        let count = menuActionCountProvider?() ?? 1
        let sensitivity = min(max(menuSensitivityProvider?() ?? Self.defaultMenuSensitivity, 0.1), 10)
        menuStepsPerTurn = 360 / DialMenuGeometry.stepAngle(actionCount: count) * sensitivity
    }

    private func updateMenu(_ tenths: Int) {
        refreshMenuTimer()
        menuTenths += tenths
        let travel = Double(menuTenths) * menuStepsPerTurn / 3600 - Double(menuSteps)
        let steps = Int(travel)
        if steps != 0 {
            menuSteps += steps
            handler?(.menuChanged(delta: steps))
        }
        menuProgress?(travel - Double(steps))
    }

    private func endMenu() {
        stopMenuTimer()
        menuIsActive = false
    }

    private func stopMenuTimer() {
        menuIdleTask?.cancel()
        menuIdleTask = nil
    }

    private func refreshMenuTimer() {
        menuDeadline = .now + baseConfiguration.menuIdleDelay
        guard menuIdleTask == nil else { return }
        menuIdleTask = Task { [weak self] in
            while let deadline = self?.menuDeadline, deadline > .now {
                do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            }
            guard !Task.isCancelled else { return }
            self?.cancel()
        }
    }
}

private struct RotationSpeed {
    private var previous: UInt64?
    private var accumulated = 0
    private var estimate = 0.0
    private var direction = 0
    private(set) var isContinuous = false

    mutating func sample(_ delta: Int, at timestamp: UInt64, resetAfter: Duration) -> Double {
        guard let previous, timestamp >= previous else {
            self = RotationSpeed(previous: timestamp, direction: delta.signum())
            return 0
        }
        let nanos = AudioConvertHostTimeToNanos(timestamp - previous)
        isContinuous = nanos <= 80_000_000
        if .nanoseconds(nanos) > resetAfter || direction != delta.signum() {
            self = RotationSpeed(previous: timestamp, direction: delta.signum(), isContinuous: isContinuous)
            return 0
        }

        // A BLE connection event can deliver several reports with one timestamp.
        accumulated += delta
        guard nanos >= 8_000_000 else { return estimate }
        let seconds = Double(nanos) / 1e9
        let sample = Double(accumulated) / seconds
        let blend = estimate == 0 ? 1 : 1 - exp(-seconds / 0.024)
        estimate += (sample - estimate) * blend
        self.previous = timestamp
        accumulated = 0
        return estimate
    }
}
