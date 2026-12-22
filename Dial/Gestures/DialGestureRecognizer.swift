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
    var buttonChanged: ((Bool) -> Void)?
    var menuActionCountProvider: (() -> Int)?
    var menuSensitivityProvider: (() -> Double)?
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
    private var waitingForRelease = false
    private var holdTask: Task<Void, Never>?
    private var confirmTask: Task<Void, Never>?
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
        guard down != isPressed || report.rotationDelta != 0 else { return }
        let time = report.timestamp == 0 ? mach_absolute_time() : report.timestamp
        if down, !isPressed {
            beginPress(at: time)
        }
        // A packet can contain the final movement and release together. Resolve motion first.
        if isPressed {
            if report.rotationDelta != 0 { pressedMotion(report.rotationTenths, at: time) }
            if !down {
                buttonChanged?(false)
                endPress(at: time)
            }
        } else if menuIsActive, tapAt == nil {
            updateMenu(report.rotationTenths, paging: false)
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
            clearTap()
            resetMotion()
        }
    }

    func cancel() {
        waitingForRelease = false
        cancelHold()
        clearTap()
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
            await confirmTask?.value
        }
    #endif

    private func elapsed(from start: UInt64, to end: UInt64) -> Duration {
        .nanoseconds(AudioConvertHostTimeToNanos(end >= start ? end - start : 0))
    }

    private func beginPress(at time: UInt64) {
        let config = configuration
        let second = tapAt.map { elapsed(from: $0, to: time) <= config.doubleClickInterval } ?? false
        if menuIsActive, tapAt != nil, !second { commitMenu() }
        buttonChanged?(true)
        clearTap()
        let jitter = pendingDegrees * 10 + residualTenths
        resetMotion()
        pressedTenths = jitter
        downAt = time
        if menuIsActive { stopMenuTimer() }
        if second {
            press = .second
            if !menuIsActive { handler?(.restoreAction) }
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
        if !menuIsActive { handler?(.holdArmed) }
    }

    private func endPress(at time: UInt64) {
        cancelHold()
        // A release may arrive in the same main-actor batch as the down report.
        if case .down = press, elapsed(from: downAt, to: time) >= configuration.pressHoldDelay { armHold() }
        let completed = press
        press = .up
        resetMotion()
        switch completed {
        case .up: return
        case .down:
            tapAt = time
            if menuIsActive {
                handler?(.menuConfirmPending)
                let interval = configuration.doubleClickInterval
                confirmTask = Task { [weak self] in
                    do { try await Task.sleep(for: interval) } catch { return }
                    guard !Task.isCancelled else { return }
                    self?.commitMenu()
                }
            } else {
                handler?(.switchAction)
            }
        case .armed:
            if menuIsActive {
                handler?(.menuToggleScope)
                resetMenuSteps()
            } else {
                handler?(.click)
            }
        case .second:
            if menuIsActive {
                handler?(.menuToggleFavorite)
            } else {
                guard (menuActionCountProvider?() ?? 1) > 0 else { return }
                menuIsActive = true
                handler?(.menuBegan)
            }
            resetMenuSteps()
        case let .turning(followsTap):
            if menuIsActive {
                resetMenuSteps()
            } else {
                handler?(.pressingChanged(isPressed: false, followsClick: followsTap))
                handler?(.interactionEnded)
            }
        }
        if menuIsActive { refreshMenuTimer() }
    }

    private func pressedMotion(_ tenths: Int, at time: UInt64) {
        pressedTenths += tenths
        if !press.isTurning {
            let tolerance = max(0, configuration.clickRotationTolerance) * 10
            guard abs(pressedTenths) > tolerance else { return }
            let followsTap = if case .second = press { true } else { false }
            cancelHold()
            press = .turning(followsTap: followsTap)
            if menuIsActive {
                resetMenuSteps()
            } else {
                let mode = pressedModeProvider?(followsTap) ?? configuration.rotationInputMode
                if mode == .continuous { pressedTenths -= pressedTenths.signum() * tolerance }
                handler?(.pressingChanged(isPressed: true, followsClick: followsTap))
            }
        }
        if menuIsActive {
            updateMenu(pressedTenths, paging: true)
            pressedTenths = 0
            return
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
        if menuIsActive { commitMenu() } else { clearTap() }
        let delta = pendingDegrees
        pendingDegrees = 0
        handler?(.rotation(delta: delta, velocity: pendingVelocity))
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

    private func clearTap() {
        confirmTask?.cancel()
        confirmTask = nil
        tapAt = nil
    }

    private func resetMenuSteps() {
        menuTenths = 0
        menuSteps = 0
        let count = menuActionCountProvider?() ?? 1
        let sensitivity = min(max(menuSensitivityProvider?() ?? Self.defaultMenuSensitivity, 0.1), 10)
        menuStepsPerTurn = 360 / DialMenuGeometry.stepAngle(actionCount: count) * sensitivity
    }

    private func updateMenu(_ tenths: Int, paging: Bool) {
        if !paging { refreshMenuTimer() }
        menuTenths += tenths
        let steps = Int(Double(menuTenths) * menuStepsPerTurn / 3600 - Double(menuSteps))
        guard steps != 0 else { return }
        menuSteps += steps
        handler?(paging ? .menuPage(delta: steps) : .menuChanged(delta: steps))
    }

    private func commitMenu() {
        clearTap()
        endMenu()
        handler?(.menuCommitted)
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
