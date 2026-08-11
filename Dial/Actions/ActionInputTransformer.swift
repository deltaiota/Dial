import Foundation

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
    private var rotationRemainder = 0.0

    mutating func transform(
        _ gesture: DialGesture,
        for action: DialAction,
        actionsDirectionReversed: Bool
    ) -> DialGesture? {
        switch gesture {
        case let .rotation(delta, velocity):
            return transformedRotation(
                delta: delta,
                velocity: velocity,
                isPressed: false,
                action: action,
                actionsDirectionReversed: actionsDirectionReversed
            )
        case let .pressRotation(delta, velocity):
            return transformedRotation(
                delta: delta,
                velocity: velocity,
                isPressed: true,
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
        rotationRemainder = 0
    }

    private mutating func transformedRotation(
        delta: Int,
        velocity: Double,
        isPressed: Bool,
        action: DialAction,
        actionsDirectionReversed: Bool
    ) -> DialGesture? {
        if activeActionID != action.id {
            activeActionID = action.id
            rotationRemainder = 0
        }

        let direction = ActionInputResolver.additionalDirectionMultiplier(
            actionsDirectionReversed: actionsDirectionReversed,
            actionDirectionReversed: action.directionReversed
        )
        let sensitivity = action.effectiveSensitivity
        let scaledDelta = Double(delta) * direction * sensitivity + rotationRemainder
        let emittedDelta = Int(scaledDelta.rounded(.towardZero))
        rotationRemainder = scaledDelta - Double(emittedDelta)
        guard emittedDelta != 0 else { return nil }

        let transformedVelocity = velocity * direction * sensitivity
        return isPressed
            ? .pressRotation(delta: emittedDelta, velocity: transformedVelocity)
            : .rotation(delta: emittedDelta, velocity: transformedVelocity)
    }
}
