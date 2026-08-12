import Foundation

nonisolated enum SteppedRotationConfiguration {
    static let defaultStepsPerRotation = 8.0
    static let supportedStepsPerRotation = 4.0 ... 36.0

    static func normalizedStepsPerRotation(_ value: Double) -> Int {
        let clamped = min(max(value, supportedStepsPerRotation.lowerBound), supportedStepsPerRotation.upperBound)
        return Int(clamped.rounded())
    }

    static func effectiveStepsPerRotation(configuredSteps: Int, sensitivity: Double) -> Int {
        min(max(Int((Double(configuredSteps) * sensitivity).rounded()), 1), 3600)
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
    private var activeStepsPerRotation: Int?
    private var rotationRemainder = 0.0
    mutating func transform(
        _ gesture: DialGesture,
        for action: DialAction,
        actionsDirectionReversed: Bool,
        steppedRotationStepsPerRotation: Int
    ) -> DialGesture? {
        switch gesture {
        case .rotation, .pressRotation:
            return transformedRotation(
                gesture,
                action: action,
                actionsDirectionReversed: actionsDirectionReversed,
                steppedRotationStepsPerRotation: steppedRotationStepsPerRotation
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
        activeStepsPerRotation = nil
        rotationRemainder = 0
    }

    private mutating func transformedRotation(
        _ gesture: DialGesture,
        action: DialAction,
        actionsDirectionReversed: Bool,
        steppedRotationStepsPerRotation: Int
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

        let direction = ActionInputResolver.additionalDirectionMultiplier(
            actionsDirectionReversed: actionsDirectionReversed,
            actionDirectionReversed: action.directionReversed
        )
        let sensitivity = action.effectiveSensitivity
        let normalizedSteps = switch action.rotationInputMode {
        case .continuous:
            max(1, steppedRotationStepsPerRotation)
        case .stepped:
            SteppedRotationConfiguration.effectiveStepsPerRotation(
                configuredSteps: steppedRotationStepsPerRotation,
                sensitivity: sensitivity
            )
        }
        if activeActionID != action.id
            || activeRotationIsPressed != isPressed
            || activeStepsPerRotation != normalizedSteps {
            activeActionID = action.id
            activeRotationIsPressed = isPressed
            activeStepsPerRotation = normalizedSteps
            rotationRemainder = 0
        }

        let directedDelta = Double(delta) * direction
        let emittedDelta: Int
        let transformedVelocity: Double
        switch action.rotationInputMode {
        case .continuous:
            let scaledDelta = directedDelta * sensitivity + rotationRemainder
            emittedDelta = Int(scaledDelta.rounded(.towardZero))
            rotationRemainder = scaledDelta - Double(emittedDelta)
            transformedVelocity = velocity * direction * sensitivity
        case .stepped:
            let degreesPerStep = 360.0 / Double(normalizedSteps)
            let scaledDelta = directedDelta + rotationRemainder
            emittedDelta = Int((scaledDelta / degreesPerStep).rounded(.towardZero))
            rotationRemainder = scaledDelta - Double(emittedDelta) * degreesPerStep
            transformedVelocity = velocity * direction / degreesPerStep
        }
        guard emittedDelta != 0 else { return nil }

        return isPressed
            ? .pressRotation(delta: emittedDelta, velocity: transformedVelocity)
            : .rotation(delta: emittedDelta, velocity: transformedVelocity)
    }
}
