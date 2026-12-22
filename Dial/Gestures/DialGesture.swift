import Foundation

/// Only the host interprets taps and menu navigation. No action sees speculative input.
nonisolated enum DialInteraction: Equatable {
    case rotation(delta: Int, velocity: Double)
    case pressRotation(delta: Int, velocity: Double)
    case pressingChanged(isPressed: Bool, followsClick: Bool)
    case switchAction
    case restoreAction
    case holdArmed
    case click
    case menuBegan
    case menuChanged(delta: Int)
    case menuPage(delta: Int)
    case menuToggleScope
    case menuToggleFavorite
    case menuConfirmPending
    case menuCommitted
    case interactionEnded
    case cancelled
}

#if DEBUG
    extension DialInteraction: Encodable {}
#endif

nonisolated enum DialGesture: Equatable {
    case rotation(delta: Int, velocity: Double)
    case pressRotation(delta: Int, velocity: Double)
    case click
    case doubleClick
    case pressingChanged(isPressed: Bool, followsClick: Bool)
    case interactionEnded
    case cancelled
}
