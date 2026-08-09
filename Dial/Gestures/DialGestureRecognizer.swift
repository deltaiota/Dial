import Foundation

@MainActor
final class DialGestureRecognizer {
    struct Configuration {
        var longPressDelay: Duration = .milliseconds(450)
        var doublePressInterval: Duration = .milliseconds(300)
    }

    var handler: ((DialGesture) -> Void)?
    var menuActionCountProvider: (() -> Int)?
    var menuSensitivityProvider: (() -> Double)?
    var directionReversedProvider: (() -> Bool)?

    private let configuration: Configuration
    private let clock = ContinuousClock()
    private var buttonState: SurfaceDialReport.ButtonState = .released
    private var longPressTask: Task<Void, Never>?
    private var singlePressTask: Task<Void, Never>?
    private var menuIsActive = false
    private var rotatedWhilePressed = false
    private var previousRotationTime: ContinuousClock.Instant?
    private var menuRotationDegrees = 0.0
    private var menuActionCount = 0

    init(configuration: Configuration = .init()) {
        self.configuration = configuration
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
        longPressTask?.cancel()
        singlePressTask?.cancel()
        longPressTask = nil
        singlePressTask = nil
        buttonState = .released
        menuIsActive = false
        rotatedWhilePressed = false
        menuRotationDegrees = 0
        menuActionCount = 0
        previousRotationTime = nil
        handler?(.cancelled)
    }

    private func handleButtonState(_ state: SurfaceDialReport.ButtonState) {
        switch state {
        case .pressed:
            rotatedWhilePressed = false
            scheduleLongPress()
        case .released:
            longPressTask?.cancel()
            longPressTask = nil

            if menuIsActive {
                menuIsActive = false
                handler?(.menuCommitted)
            } else if rotatedWhilePressed {
                rotatedWhilePressed = false
                handler?(.interactionEnded)
            } else {
                registerClick()
            }
        }
    }

    private func handleRotation(_ physicalDelta: Int) {
        let delta = (directionReversedProvider?() == true ? -1 : 1) * physicalDelta
        let velocity = rotationVelocity(delta: delta)

        if buttonState == .pressed {
            if menuIsActive {
                let sensitivity = min(max(menuSensitivityProvider?() ?? 2, 0.1), 10)
                menuRotationDegrees += Double(delta) * sensitivity
                let stepDegrees = 360.0 / Double(max(menuActionCount, 1))
                let steps = Int(menuRotationDegrees / stepDegrees)
                if steps != 0 {
                    menuRotationDegrees -= Double(steps) * stepDegrees
                    handler?(.menuChanged(delta: steps))
                }
            } else {
                longPressTask?.cancel()
                longPressTask = nil
                rotatedWhilePressed = true
                handler?(.pressAndRotate(delta: delta, velocity: velocity))
            }
        } else {
            handler?(.rotate(delta: delta, velocity: velocity))
        }
    }

    private func scheduleLongPress() {
        longPressTask?.cancel()
        longPressTask = Task { [weak self, configuration] in
            try? await Task.sleep(for: configuration.longPressDelay)
            guard !Task.isCancelled, let self, buttonState == .pressed, !rotatedWhilePressed else { return }

            menuIsActive = true
            menuRotationDegrees = 0
            menuActionCount = max(1, menuActionCountProvider?() ?? 1)
            handler?(.menuBegan)
        }
    }

    private func registerClick() {
        if singlePressTask != nil {
            singlePressTask?.cancel()
            singlePressTask = nil
            handler?(.doublePress)
            return
        }

        singlePressTask = Task { [weak self, configuration] in
            try? await Task.sleep(for: configuration.doublePressInterval)
            guard !Task.isCancelled, let self else { return }

            singlePressTask = nil
            handler?(.press)
        }
    }

    private func rotationVelocity(delta: Int) -> Double {
        let now = clock.now
        defer { previousRotationTime = now }
        guard let previousRotationTime else { return 0 }

        let components = previousRotationTime.duration(to: now).components
        let interval = Double(components.seconds) + Double(components.attoseconds) / 1e18
        return Double(delta) / max(interval, 0.001)
    }
}
