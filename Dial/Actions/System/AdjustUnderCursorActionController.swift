import Foundation

@MainActor
protocol AdjustableSliderTarget: AnyObject {
    var label: String? { get }
    var normalizedValue: Double? { get }
    func setNormalizedValue(_ value: Double) -> Bool
}

@MainActor
struct AdjustUnderCursorActionController {
    typealias TargetLookup = @MainActor () -> (any AdjustableSliderTarget)?

    private let targetLookup: TargetLookup
    private var target: (any AdjustableSliderTarget)?
    private var didLookupTarget = false
    private var intendedValue: Double?
    private(set) var shouldShowHint = false
    var label: String? { target?.label }

    init(targetLookup: @escaping TargetLookup = { AXSliderUnderCursorLocator.target() }) {
        self.targetLookup = targetLookup
    }

    mutating func perform(_ gesture: DialGesture) -> Double? {
        if gesture == .interactionEnded || gesture == .cancelled {
            reset()
            return nil
        }
        guard let rotation = gesture.rotation, rotation.delta != 0 else { return nil }

        shouldShowHint = false
        if !didLookupTarget {
            didLookupTarget = true
            target = targetLookup()
            intendedValue = target?.normalizedValue
            shouldShowHint = intendedValue == nil
        }
        guard let target, let current = intendedValue else { return nil }

        let divisor = rotation.isPressed ? 1800.0 : 360.0
        let next = min(1, max(0, current + Double(rotation.delta) / divisor))
        guard next != current else { return current }
        guard target.setNormalizedValue(next), let measured = target.normalizedValue else {
            shouldShowHint = true
            intendedValue = nil
            return nil
        }
        intendedValue = next
        return measured
    }

    mutating func reset() {
        target = nil
        didLookupTarget = false
        shouldShowHint = false
        intendedValue = nil
    }
}
