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
        var decayRate = 12.0
        var maximumVelocity = 2400.0
        var minimumVelocity = 12.0
        var fallbackSampleDuration = 0.075
        var inputBlend = 0.7
    }

    private(set) var velocity = 0.0
    private let configuration: Configuration

    init(configuration: Configuration = .init()) {
        self.configuration = configuration
    }

    var isAtRest: Bool {
        velocity == 0
    }

    mutating func ingest(delta: Int, reportedVelocity: Double, pointsPerStep: Int) {
        guard delta != 0 else { return }
        let scale = Double(max(1, pointsPerStep))
        let distance = Double(delta) * scale
        let reportedPointsPerSecond = reportedVelocity * scale
        let candidate = if reportedPointsPerSecond.sign == distance.sign,
                           abs(reportedPointsPerSecond) >= configuration.minimumVelocity {
            reportedPointsPerSecond
        } else {
            distance / configuration.fallbackSampleDuration
        }
        let clampedCandidate = min(max(candidate, -configuration.maximumVelocity), configuration.maximumVelocity)

        if velocity == 0 || velocity.sign != clampedCandidate.sign {
            velocity = clampedCandidate
        } else {
            velocity = velocity * (1 - configuration.inputBlend) + clampedCandidate * configuration.inputBlend
        }
    }

    mutating func advance(by seconds: Double) -> Double {
        guard seconds > 0, velocity != 0 else { return 0 }

        let emittedPixels = velocity * seconds
        velocity *= exp(-configuration.decayRate * seconds)
        if abs(velocity) < configuration.minimumVelocity {
            velocity = 0
        }
        return emittedPixels
    }

    mutating func reset() {
        velocity = 0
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
        if task != nil, axis != self.axis {
            state.reset()
        }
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
                let pixels = state.advance(by: min(seconds, 0.05))
                if pixels != 0 {
                    emit(pixels, axis)
                }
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
