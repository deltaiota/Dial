import Foundation

nonisolated enum DialGesture: Equatable {
    case rotation(delta: Int, velocity: Double)
    case pressRotation(delta: Int, velocity: Double)
    case clickPending
    case click
    case doubleClick
    case pressingChanged(isPressed: Bool, followsClick: Bool)
    case menuBegan
    case menuChanged(delta: Int)
    case menuCommitted
    case interactionEnded
    case cancelled
}

#if DEBUG
    extension DialGesture: Encodable {}
#endif
