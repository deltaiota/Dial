import CoreAudio
import DialAdapterKit
import Foundation

@MainActor
final class DialGestureRecognizer {
    struct Configuration {
        var pressHoldDelay: Duration = .milliseconds(250)
        var menuHoldDelay: Duration = .milliseconds(600)
        var doubleClickInterval: Duration = .milliseconds(300)
        var clickRotationTolerance = 5
        var releasedRotationDelay: Duration = .milliseconds(24)
        var velocityResetDelay: Duration = .milliseconds(250)
        var rotationInputMode: DialRotationInputMode = .continuous
    }

    var handler: ((DialGesture) -> Void)?
    var buttonChanged: ((Bool) -> Void)?
    var menuActionCountProvider: (() -> Int)?
    var menuSensitivityProvider: (() -> Double)?
    var clickPolicyProvider: (() -> DialClickPolicy)?
    var configurationProvider: (() -> Configuration)?

    private struct PendingClick {
        let id: Int
        let policy: DialClickPolicy
        let deadline: ContinuousClock.Instant
    }

    private let baseConfiguration: Configuration
    private let clock = ContinuousClock()
    private var buttonState: SurfaceDialReport.ButtonState = .released
    private var waitingForRelease = false
    private var pressTask: Task<Void, Never>?
    private var menuTask: Task<Void, Never>?
    private var pendingClickTask: Task<Void, Never>?
    private var pendingReleasedRotationTask: Task<Void, Never>?
    private var pendingClick: PendingClick?
    private var nextPendingClickID = 0
    private var currentPressPolicy: DialClickPolicy = .singleOnly
    private var currentPressStart: ContinuousClock.Instant?
    private var isSecondClickCandidate = false
    private var menuIsActive = false
    private var pressingIsActive = false
    private var rotatedWhilePressed = false
    private var pressFollowsClick = false
    private var pendingPressedRotation = 0
    private var pendingReleasedRotation = 0
    private var pendingReleasedRotationVelocity = 0.0
    private var speed = RotationSpeed()
    private var residualTenths = 0
    private var menuRotationTenths = 0
    private var menuSteps = 0
    private var menuStepsPerTurn = 0.0

    init(configuration: Configuration = .init()) {
        self.baseConfiguration = configuration
    }

    var isPressed: Bool {
        buttonState == .pressed
    }

    func process(_ report: SurfaceDialReport) {
        if waitingForRelease {
            waitingForRelease = report.buttonState == .pressed
            return
        }
        if report.buttonState != buttonState {
            residualTenths = 0
            speed = RotationSpeed()
            buttonState = report.buttonState
            buttonChanged?(isPressed)
            handleButtonState(report.buttonState)
        }

        guard report.rotationDelta != 0 else { return }
        if menuIsActive {
            updateMenuRotation(report.rotationTenths)
            return
        }

        // Adapter gestures use whole degrees. Preserve sub-degree movement across reports, not across gestures.
        residualTenths += report.rotationTenths
        let degrees = residualTenths / 10
        residualTenths %= 10
        if degrees != 0 {
            let timestamp = report.timestamp == 0 ? mach_absolute_time() : report.timestamp
            handleRotation(degrees, timestamp: timestamp)
        }
    }

    func discardPendingInput() {
        residualTenths = 0
        clearPendingClick()
        clearPendingReleasedRotation()
        speed = RotationSpeed()
        guard isPressed else { return }
        cancel()
        waitingForRelease = true
    }

    func cancel() {
        waitingForRelease = false
        cancelHoldTasks()
        clearPendingClick()
        clearPendingReleasedRotation()
        if pressingIsActive {
            handler?(.pressingChanged(isPressed: false, followsClick: pressFollowsClick))
        }
        buttonState = .released
        currentPressStart = nil
        isSecondClickCandidate = false
        menuIsActive = false
        pressingIsActive = false
        rotatedWhilePressed = false
        pressFollowsClick = false
        pendingPressedRotation = 0
        residualTenths = 0
        speed = RotationSpeed()
        handler?(.cancelled)
    }

    #if DEBUG
        func finishReplay() async {
            // The final report can still be waiting for click disambiguation or the rotation buffer.
            await pendingReleasedRotationTask?.value
            await pendingClickTask?.value
        }
    #endif

    private var configuration: Configuration {
        configurationProvider?() ?? baseConfiguration
    }

    private var clickPolicy: DialClickPolicy {
        clickPolicyProvider?() ?? .singleOnly
    }

    private func handleButtonState(_ state: SurfaceDialReport.ButtonState) {
        switch state {
        case .pressed:
            beginPress()
        case .released:
            endPress()
        }
    }

    private func beginPress() {
        let now = clock.now
        currentPressPolicy = clickPolicy
        currentPressStart = now
        pressingIsActive = false
        rotatedWhilePressed = false
        pendingPressedRotation = consumePendingReleasedRotation()
        pressFollowsClick = false
        isSecondClickCandidate = false

        if let pendingClick {
            if pendingClick.policy == currentPressPolicy,
               currentPressPolicy != .singleOnly,
               now <= pendingClick.deadline {
                pendingClickTask?.cancel()
                pendingClickTask = nil
                pressFollowsClick = true
                isSecondClickCandidate = true
            } else {
                resolvePendingClick()
            }
        }

        scheduleHoldTasks()
    }

    private func endPress() {
        cancelHoldTasks()

        if menuIsActive {
            menuIsActive = false
            handler?(.menuCommitted)
        } else if pressingIsActive {
            pressingIsActive = false
            handler?(.pressingChanged(isPressed: false, followsClick: pressFollowsClick))
            handler?(.interactionEnded)
        } else if isSecondClickCandidate {
            clearPendingClick()
            handler?(.doubleClick)
        } else {
            registerFirstClick()
        }

        currentPressStart = nil
        isSecondClickCandidate = false
        rotatedWhilePressed = false
        pressFollowsClick = false
        pendingPressedRotation = 0
    }

    private func handleRotation(_ delta: Int, timestamp: UInt64) {
        let velocity = speed.sample(delta, at: timestamp, resetAfter: baseConfiguration.velocityResetDelay)

        guard buttonState == .pressed else {
            bufferReleasedRotation(delta: delta, velocity: velocity)
            return
        }

        if pressingIsActive {
            rotatedWhilePressed = true
            menuTask?.cancel()
            menuTask = nil
            let movement = delta + pendingPressedRotation
            pendingPressedRotation = 0
            if movement != 0 {
                handler?(.pressRotation(delta: movement, velocity: velocity))
            }
            return
        }

        pendingPressedRotation += delta
        let configuration = configuration
        let tolerance = max(0, configuration.clickRotationTolerance)
        guard abs(pendingPressedRotation) > tolerance else { return }

        // A full first detent includes the movement that disambiguated the press from a click.
        let slop = configuration.rotationInputMode == .stepped ? 0 : tolerance
        let emittedDelta = pendingPressedRotation - pendingPressedRotation.signum() * slop
        pendingPressedRotation = 0
        rotatedWhilePressed = true
        cancelHoldTasks()
        activatePressing()
        handler?(.pressRotation(delta: emittedDelta, velocity: velocity))
    }

    private func scheduleHoldTasks() {
        cancelHoldTasks()
        let configuration = configuration
        pressTask = Task { [weak self] in
            do {
                try await Task.sleep(for: configuration.pressHoldDelay)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            pressTask = nil
            guard buttonState == .pressed, !rotatedWhilePressed, !menuIsActive else { return }
            activatePressing()
        }

        let menuDelay = max(
            configuration.menuHoldDelay,
            configuration.pressHoldDelay + .milliseconds(1)
        )
        menuTask = Task { [weak self] in
            do {
                try await Task.sleep(for: menuDelay)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            menuTask = nil
            guard buttonState == .pressed, !rotatedWhilePressed, !menuIsActive else { return }
            activateMenu()
        }
    }

    private func activatePressing() {
        guard !pressingIsActive else { return }
        flushPendingClickBeforePressIfNeeded()
        pressingIsActive = true
        if configuration.rotationInputMode == .continuous {
            pendingPressedRotation = 0
        }
        handler?(.pressingChanged(isPressed: true, followsClick: pressFollowsClick))
    }

    private func activateMenu() {
        pressTask?.cancel()
        pressTask = nil
        activatePressing()
        if pressingIsActive {
            pressingIsActive = false
            handler?(.pressingChanged(isPressed: false, followsClick: pressFollowsClick))
            handler?(.interactionEnded)
        }

        menuIsActive = true
        menuRotationTenths = 0
        menuSteps = 0
        let count = menuActionCountProvider?() ?? 1
        let sensitivity = min(max(menuSensitivityProvider?() ?? 2, 0.1), 10)
        menuStepsPerTurn = 360 / DialMenuGeometry.stepAngle(actionCount: count) * sensitivity
        handler?(.menuBegan)
    }

    private func updateMenuRotation(_ tenths: Int) {
        menuRotationTenths += tenths
        let steps = Int(Double(menuRotationTenths) * menuStepsPerTurn / 3600 - Double(menuSteps))
        guard steps != 0 else { return }
        menuSteps += steps
        handler?(.menuChanged(delta: steps))
    }

    private func registerFirstClick() {
        switch currentPressPolicy {
        case .singleOnly:
            resolvePendingClick()
            handler?(.click)
        case .additiveDoubleClick:
            handler?(.click)
            schedulePendingClick(policy: .additiveDoubleClick)
        case .exclusiveDoubleClick:
            handler?(.clickPending)
            schedulePendingClick(policy: .exclusiveDoubleClick)
        }
    }

    private func schedulePendingClick(policy: DialClickPolicy) {
        clearPendingClick()
        let interval = configuration.doubleClickInterval
        let startedAt = currentPressStart ?? clock.now
        let deadline = startedAt.advanced(by: interval)
        let remaining = clock.now.duration(to: deadline)
        guard remaining > .zero else {
            if policy == .exclusiveDoubleClick {
                handler?(.click)
            }
            return
        }

        nextPendingClickID &+= 1
        let id = nextPendingClickID
        pendingClick = .init(id: id, policy: policy, deadline: deadline)
        pendingClickTask = Task { [weak self] in
            do {
                try await Task.sleep(for: remaining)
            } catch {
                return
            }
            guard !Task.isCancelled, let self, pendingClick?.id == id else { return }
            resolvePendingClick()
        }
    }

    private func resolvePendingClick() {
        guard let pendingClick else { return }
        clearPendingClick()
        if pendingClick.policy == .exclusiveDoubleClick {
            handler?(.click)
        }
    }

    private func flushPendingClickBeforePressIfNeeded() {
        guard pressFollowsClick, pendingClick != nil else { return }
        resolvePendingClick()
        isSecondClickCandidate = false
    }

    private func clearPendingClick() {
        pendingClickTask?.cancel()
        pendingClickTask = nil
        pendingClick = nil
    }

    private func bufferReleasedRotation(delta: Int, velocity: Double) {
        pendingReleasedRotation += delta
        pendingReleasedRotationVelocity = velocity

        // Only the onset can be button-down jitter. Don't group an established turn into 24 ms bursts.
        if (speed.isContinuous && pendingReleasedRotationTask == nil) || abs(pendingReleasedRotation) > max(0, configuration.clickRotationTolerance) {
            emitPendingReleasedRotation()
            return
        }
        guard pendingReleasedRotationTask == nil else { return }

        let delay = configuration.releasedRotationDelay
        pendingReleasedRotationTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled, let self, buttonState == .released else { return }
            emitPendingReleasedRotation()
        }
    }

    private func emitPendingReleasedRotation() {
        pendingReleasedRotationTask?.cancel()
        pendingReleasedRotationTask = nil
        let delta = pendingReleasedRotation
        let velocity = pendingReleasedRotationVelocity
        pendingReleasedRotation = 0
        pendingReleasedRotationVelocity = 0
        guard delta != 0 else { return }
        handler?(.rotation(delta: delta, velocity: velocity))
    }

    private func consumePendingReleasedRotation() -> Int {
        pendingReleasedRotationTask?.cancel()
        pendingReleasedRotationTask = nil
        let delta = pendingReleasedRotation
        pendingReleasedRotation = 0
        pendingReleasedRotationVelocity = 0
        return delta
    }

    private func clearPendingReleasedRotation() {
        pendingReleasedRotationTask?.cancel()
        pendingReleasedRotationTask = nil
        pendingReleasedRotation = 0
        pendingReleasedRotationVelocity = 0
    }

    private func cancelHoldTasks() {
        pressTask?.cancel()
        menuTask?.cancel()
        pressTask = nil
        menuTask = nil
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
