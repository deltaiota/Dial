import Foundation

nonisolated enum DialGesture: Equatable {
    case rotate(delta: Int, velocity: Double)
    case pressAndRotate(delta: Int, velocity: Double)
    case press
    case doublePress
    case menuBegan
    case menuChanged(delta: Int)
    case menuCommitted
    case interactionEnded
    case cancelled
}
