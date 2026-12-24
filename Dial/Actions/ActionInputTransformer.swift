import Foundation

nonisolated enum SteppedRotationConfiguration {
    static let defaultStepsPerRotation = 8.0
    static let supportedStepsPerRotation = 4.0 ... 36.0

    static func normalizedStepsPerRotation(_ value: Double) -> Int {
        let clamped = min(max(value, supportedStepsPerRotation.lowerBound), supportedStepsPerRotation.upperBound)
        return Int(clamped.rounded())
    }
}

nonisolated enum ActionInputResolver {
    static func directionIsReversed(
        globalDirectionReversed: Bool,
        actionsDirectionReversed: Bool,
        actionDirectionReversed: Bool
    ) -> Bool {
        var isReversed = globalDirectionReversed
        if actionsDirectionReversed { isReversed.toggle() }
        if actionDirectionReversed { isReversed.toggle() }
        return isReversed
    }

    static func additionalDirectionMultiplier(
        actionsDirectionReversed: Bool,
        actionDirectionReversed: Bool
    ) -> Double {
        directionIsReversed(
            globalDirectionReversed: false,
            actionsDirectionReversed: actionsDirectionReversed,
            actionDirectionReversed: actionDirectionReversed
        ) ? -1 : 1
    }

    static func hapticsEnabled(globalEnabled: Bool, actionEnabled: Bool) -> Bool {
        globalEnabled && actionEnabled
    }
}

nonisolated struct ActionInputTransformer {
    private var activeActionID: UUID?
    private var activeRotationIsPressed: Bool?
    private var rotationRemainder = 0.0
    private(set) var detentFraction: Double?
    private let stepsPerRotation: Int

    init(stepsPerRotation: Double = SteppedRotationConfiguration.defaultStepsPerRotation) {
        self.stepsPerRotation = SteppedRotationConfiguration.normalizedStepsPerRotation(stepsPerRotation)
    }

    mutating func transform(
        _ gesture: DialGesture,
        for action: DialAction,
        actionsDirectionReversed: Bool
    ) -> DialGesture? {
        switch gesture {
        case .rotation, .pressRotation:
            return transformedRotation(
                gesture,
                action: action,
                actionsDirectionReversed: actionsDirectionReversed
            )
        case .interactionEnded, .cancelled:
            reset()
            return gesture
        default:
            return gesture
        }
    }

    mutating func reset() {
        activeActionID = nil
        activeRotationIsPressed = nil
        rotationRemainder = 0
        detentFraction = nil
    }

    private mutating func transformedRotation(
        _ gesture: DialGesture,
        action: DialAction,
        actionsDirectionReversed: Bool
    ) -> DialGesture? {
        let delta: Int
        let velocity: Double
        let isPressed: Bool
        switch gesture {
        case let .rotation(rotationDelta, rotationVelocity):
            delta = rotationDelta
            velocity = rotationVelocity
            isPressed = false
        case let .pressRotation(rotationDelta, rotationVelocity):
            delta = rotationDelta
            velocity = rotationVelocity
            isPressed = true
        default:
            return gesture
        }

        if activeActionID != action.id || activeRotationIsPressed != isPressed {
            activeActionID = action.id
            activeRotationIsPressed = isPressed
            rotationRemainder = 0
        }

        let direction = ActionInputResolver.additionalDirectionMultiplier(
            actionsDirectionReversed: actionsDirectionReversed,
            actionDirectionReversed: action.directionReversed
        )
        let stepped = action.rotationInputMode(pressed: isPressed) == .stepped
        let actionStepsPerRotation = action.detentsPerRotation.map(
            SteppedRotationConfiguration.normalizedStepsPerRotation
        ) ?? stepsPerRotation
        let scale = direction * (stepped ? Double(actionStepsPerRotation) : action.effectiveSensitivity)
        let threshold = stepped ? 360.0 / action.effectiveSensitivity : 1.0
        // Accumulate before dividing so non-divisors of 360 still yield exactly one turn's steps.
        rotationRemainder += Double(delta) * scale
        let emittedDelta = Int(rotationRemainder / threshold)
        rotationRemainder -= Double(emittedDelta) * threshold
        detentFraction = stepped ? rotationRemainder / threshold : nil
        guard emittedDelta != 0 else { return nil }

        let transformedVelocity = velocity * scale / threshold

        return isPressed
            ? .pressRotation(delta: emittedDelta, velocity: transformedVelocity)
            : .rotation(delta: emittedDelta, velocity: transformedVelocity)
    }
}
