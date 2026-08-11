import Foundation

@MainActor
final class DialGestureRecognizer {
    struct Configuration {
        var pressHoldDelay: Duration = .milliseconds(250)
        var menuHoldDelay: Duration = .milliseconds(600)
        var doubleClickInterval: Duration = .milliseconds(300)
        var clickRotationTolerance = 2
        var velocityResetDelay: Duration = .milliseconds(250)
    }

    var handler: ((DialGesture) -> Void)?
    var menuActionCountProvider: (() -> Int)?
    var menuSensitivityProvider: (() -> Double)?
    var doubleClickEnabledProvider: (() -> Bool)?
    var configurationProvider: (() -> Configuration)?

    private let baseConfiguration: Configuration
    private let clock = ContinuousClock()
    private var buttonState: SurfaceDialReport.ButtonState = .released
    private var pressTask: Task<Void, Never>?
    private var menuTask: Task<Void, Never>?
    private var pendingClickTask: Task<Void, Never>?
    private var menuIsActive = false
    private var pressingIsActive = false
    private var rotatedWhilePressed = false
    private var pressFollowsClick = false
    private var pendingPressedRotation = 0
    private var previousRotationTime: ContinuousClock.Instant?
    private var menuRotationDegrees = 0.0
    private var menuActionCount = 0

    init(configuration: Configuration = .init()) {
        self.baseConfiguration = configuration
    }

    var isPressed: Bool {
        buttonState == .pressed
    }

    func process(_ report: SurfaceDialReport) {
        if report.buttonState != buttonState {
            buttonState = report.buttonState
            handleButtonState(report.buttonState)
        }

        if report.rotationDelta != 0 {
            handleRotation(report.rotationDelta)
        }
    }

    func cancel() {
        cancelHoldTasks()
        pendingClickTask?.cancel()
        pendingClickTask = nil
        if pressingIsActive {
            handler?(.pressingChanged(isPressed: false, followsClick: pressFollowsClick))
        }
        buttonState = .released
        menuIsActive = false
        pressingIsActive = false
        rotatedWhilePressed = false
        pressFollowsClick = false
        pendingPressedRotation = 0
        menuRotationDegrees = 0
        menuActionCount = 0
        previousRotationTime = nil
        handler?(.cancelled)
    }

    private var configuration: Configuration {
        configurationProvider?() ?? baseConfiguration
    }

    private var recognizesDoubleClick: Bool {
        doubleClickEnabledProvider?() ?? false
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
        pressingIsActive = false
        rotatedWhilePressed = false
        pendingPressedRotation = 0
        pressFollowsClick = recognizesDoubleClick && pendingClickTask != nil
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
        } else {
            registerClick()
        }

        rotatedWhilePressed = false
        pressFollowsClick = false
        pendingPressedRotation = 0
    }

    private func handleRotation(_ delta: Int) {
        let velocity = rotationVelocity(delta: delta)

        guard buttonState == .pressed else {
            handler?(.rotation(delta: delta, velocity: velocity))
            return
        }

        if menuIsActive {
            updateMenuRotation(delta)
            return
        }

        if pressingIsActive {
            rotatedWhilePressed = true
            menuTask?.cancel()
            menuTask = nil
            handler?(.pressRotation(delta: delta, velocity: velocity))
            return
        }

        pendingPressedRotation += delta
        guard abs(pendingPressedRotation) > max(0, configuration.clickRotationTolerance) else { return }

        let accumulatedDelta = pendingPressedRotation
        rotatedWhilePressed = true
        cancelHoldTasks()
        activatePressing()
        pendingPressedRotation = 0
        handler?(.pressRotation(delta: accumulatedDelta, velocity: velocity))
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
        pendingPressedRotation = 0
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
        menuRotationDegrees = 0
        menuActionCount = max(1, menuActionCountProvider?() ?? 1)
        handler?(.menuBegan)
    }

    private func updateMenuRotation(_ delta: Int) {
        let sensitivity = min(max(menuSensitivityProvider?() ?? 2, 0.1), 10)
        menuRotationDegrees += Double(delta) * sensitivity
        let stepDegrees = 360.0 / Double(max(menuActionCount, 1))
        let steps = Int(menuRotationDegrees / stepDegrees)
        guard steps != 0 else { return }

        menuRotationDegrees -= Double(steps) * stepDegrees
        handler?(.menuChanged(delta: steps))
    }

    private func registerClick() {
        guard recognizesDoubleClick else {
            if pendingClickTask != nil {
                pendingClickTask?.cancel()
                pendingClickTask = nil
                handler?(.click)
            }
            handler?(.click)
            return
        }

        if pendingClickTask != nil {
            pendingClickTask?.cancel()
            pendingClickTask = nil
            handler?(.doubleClick)
            return
        }

        let interval = configuration.doubleClickInterval
        pendingClickTask = Task { [weak self] in
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            pendingClickTask = nil
            handler?(.click)
        }
    }

    private func flushPendingClickBeforePressIfNeeded() {
        guard pressFollowsClick, pendingClickTask != nil else { return }
        pendingClickTask?.cancel()
        pendingClickTask = nil
        handler?(.click)
    }

    private func cancelHoldTasks() {
        pressTask?.cancel()
        menuTask?.cancel()
        pressTask = nil
        menuTask = nil
    }

    private func rotationVelocity(delta: Int) -> Double {
        let now = clock.now
        defer { previousRotationTime = now }
        guard let previousRotationTime else { return 0 }

        let interval = previousRotationTime.duration(to: now)
        guard interval <= configuration.velocityResetDelay else { return 0 }
        let components = interval.components
        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        return Double(delta) / max(seconds, 0.001)
    }
}
