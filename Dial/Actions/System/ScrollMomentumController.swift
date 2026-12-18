import Foundation

nonisolated enum ScrollAxis: Equatable {
    case vertical
    case horizontal

    static func forPressState(_ isPressed: Bool) -> Self {
        isPressed ? .horizontal : .vertical
    }
}

nonisolated enum ScrollEventMapping {
    static func deltas(for value: Double, axis: ScrollAxis) -> (vertical: Double, horizontal: Double) {
        switch axis {
        case .vertical:
            (value, 0)
        case .horizontal:
            (0, -value)
        }
    }
}

nonisolated struct ScrollMomentumState {
    struct Configuration {
        var baseDecayRate = 8.0
        var lowSpeedDecayBoost = 12.0
        var responseRate = 22.0
        var maximumVelocity = 2400.0
        var minimumVelocity = 8.0
        var velocityAtMaximumScale = 120.0
        var minimumScaleFactor = 0.5
        var fallbackSampleDuration = 0.12
        var inputBlend = 0.7
    }

    private(set) var velocity = 0.0
    private(set) var targetVelocity = 0.0
    private var pixelRemainder = 0.0
    private let configuration: Configuration

    init(configuration: Configuration = .init()) {
        self.configuration = configuration
    }

    var isAtRest: Bool {
        velocity == 0 && targetVelocity == 0
    }

    mutating func ingest(delta: Int, reportedVelocity: Double, pointsPerStep: Int) {
        guard delta != 0 else { return }
        let maximumScale = Double(max(1, pointsPerStep))
        let minimumScale = max(1, maximumScale * configuration.minimumScaleFactor)
        let normalizedSpeed = min(abs(reportedVelocity) / configuration.velocityAtMaximumScale, 1)
        let easedSpeed = normalizedSpeed * normalizedSpeed * (3 - 2 * normalizedSpeed)
        let scale = minimumScale + (maximumScale - minimumScale) * easedSpeed
        let distance = Double(delta) * scale
        let candidate = if reportedVelocity.sign == distance.sign,
                           abs(reportedVelocity) > 0 {
            reportedVelocity * scale
        } else {
            distance / configuration.fallbackSampleDuration
        }
        let clampedCandidate = min(max(candidate, -configuration.maximumVelocity), configuration.maximumVelocity)

        if targetVelocity == 0 || targetVelocity.sign != clampedCandidate.sign {
            pixelRemainder = 0
            velocity = 0
            targetVelocity = clampedCandidate
        } else {
            targetVelocity = targetVelocity * (1 - configuration.inputBlend)
                + clampedCandidate * configuration.inputBlend
        }
    }

    mutating func advance(by seconds: Double) -> Double {
        guard seconds > 0, !isAtRest else { return 0 }

        let response = 1 - exp(-configuration.responseRate * seconds)
        velocity += (targetVelocity - velocity) * response
        let emittedPixels = velocity * seconds
        let normalizedTarget = min(abs(targetVelocity) / configuration.maximumVelocity, 1)
        let decayRate = configuration.baseDecayRate
            + configuration.lowSpeedDecayBoost * (1 - normalizedTarget)
        targetVelocity *= exp(-decayRate * seconds)

        if abs(targetVelocity) < configuration.minimumVelocity,
           abs(velocity) < configuration.minimumVelocity {
            velocity = 0
            targetVelocity = 0
        }
        return emittedPixels
    }

    mutating func advancePixels(by seconds: Double) -> Double {
        let distance = advance(by: seconds) + pixelRemainder
        let whole = distance.rounded()
        pixelRemainder = distance - whole
        return whole
    }

    mutating func reset() {
        velocity = 0
        targetVelocity = 0
        pixelRemainder = 0
    }
}

@MainActor
final class ScrollMomentumController {
    typealias EmitHandler = (_ pixels: Double, _ axis: ScrollAxis) -> Void

    var isActive: Bool {
        task != nil
    }

    private let emit: EmitHandler
    private let activityChanged: (Bool) -> Void
    private let clock = ContinuousClock()
    private var state = ScrollMomentumState()
    private var axis: ScrollAxis = .vertical
    private var task: Task<Void, Never>?
    private var generation = 0
    private var hapticIsActive = false

    init(
        emit: @escaping EmitHandler,
        activityChanged: @escaping (Bool) -> Void
    ) {
        self.emit = emit
        self.activityChanged = activityChanged
    }

    func ingest(
        delta: Int,
        velocity: Double,
        axis: ScrollAxis,
        configuration: DialAction.ScrollConfiguration,
        hapticsEnabled: Bool
    ) {
        guard delta != 0 else { return }
        if axis != self.axis { state.reset() }
        self.axis = axis
        state.ingest(
            delta: delta,
            reportedVelocity: velocity,
            pointsPerStep: configuration.pointsPerStep
        )
        setHapticActive(hapticsEnabled)
        guard task == nil else { return }
        start()
    }

    func cancel() {
        generation &+= 1
        task?.cancel()
        task = nil
        state.reset()
        setHapticActive(false)
    }

    private func start() {
        generation &+= 1
        let generation = generation
        task = Task { [weak self] in
            guard let self else { return }
            var previous = clock.now
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(8))
                } catch {
                    return
                }

                let now = clock.now
                let duration = previous.duration(to: now).components
                previous = now
                let seconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
                let pixels = state.advancePixels(by: min(seconds, 0.05))
                if pixels != 0 { emit(pixels, axis) }
                if state.isAtRest {
                    finish(generation: generation)
                    return
                }
            }
        }
    }

    private func finish(generation: Int) {
        guard generation == self.generation else { return }
        task = nil
        state.reset()
        setHapticActive(false)
    }

    private func setHapticActive(_ active: Bool) {
        guard active != hapticIsActive else { return }
        hapticIsActive = active
        activityChanged(active)
    }
}
