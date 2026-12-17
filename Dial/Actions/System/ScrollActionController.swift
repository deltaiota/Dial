import AppKit

@MainActor
final class ScrollActionController {
    private let device: SurfaceDialDevice
    init(device: SurfaceDialDevice) { self.device = device }
    private lazy var scrollMomentum = ScrollMomentumController(
        emit: { [weak self] pixels, axis in
            self?.postPixelScroll(pixels, axis: axis)
        },
        activityChanged: { [weak device] active in
            if active {
                device?.startContinuousFeedback()
            } else {
                device?.stopContinuousFeedback()
            }
        }
    )
    func cancel() { scrollMomentum.cancel() }
    func perform(
        _ gesture: DialGesture,
        configuration: DialAction.ScrollConfiguration,
        mode: DialRotationInputMode,
        hapticsEnabled: Bool
    ) {
        guard let rotation = gesture.rotation else {
            switch gesture {
            case .pressingChanged(isPressed: false, followsClick: _), .interactionEnded:
                break
            case .click:
                scrollMomentum.cancel()
                postMouseClick(.center)
            default:
                scrollMomentum.cancel()
            }
            return
        }

        let axis = ScrollAxis.forPressState(rotation.isPressed)
        switch mode {
        case .continuous:
            scrollMomentum.ingest(
                delta: rotation.delta,
                velocity: rotation.velocity,
                axis: axis,
                configuration: configuration,
                hapticsEnabled: hapticsEnabled
            )
        case .stepped:
            scrollMomentum.cancel()
            postSteppedScroll(rotation.delta, axis: axis)
        }
    }

    private func postPixelScroll(_ value: Double, axis: ScrollAxis) {
        guard value != 0 else { return }
        let deltas = ScrollEventMapping.deltas(for: value, axis: axis)
        let vertical = Int32(clamping: Int(deltas.vertical.rounded()))
        let horizontal = Int32(clamping: Int(deltas.horizontal.rounded()))
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: vertical,
            wheel2: horizontal,
            wheel3: 0
        )
        event?.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event?.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: deltas.vertical)
        event?.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: deltas.horizontal)
        event?.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(vertical))
        event?.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(horizontal))
        event?.post(tap: .cghidEventTap)
    }

    private func postSteppedScroll(_ value: Int, axis: ScrollAxis) {
        guard value != 0 else { return }
        let deltas = ScrollEventMapping.deltas(for: Double(value), axis: axis)
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: 2,
            wheel1: Int32(clamping: Int(deltas.vertical)),
            wheel2: Int32(clamping: Int(deltas.horizontal)),
            wheel3: 0
        )
        event?.post(tap: .cghidEventTap)
    }

    private func postMouseClick(_ button: CGMouseButton) {
        let position = CGEvent(source: nil)?.location ?? .zero
        let downType: CGEventType = button == .center ? .otherMouseDown : .leftMouseDown
        let upType: CGEventType = button == .center ? .otherMouseUp : .leftMouseUp
        CGEvent(
            mouseEventSource: nil,
            mouseType: downType,
            mouseCursorPosition: position,
            mouseButton: button
        )?.post(tap: .cghidEventTap)
        CGEvent(
            mouseEventSource: nil,
            mouseType: upType,
            mouseCursorPosition: position,
            mouseButton: button
        )?.post(tap: .cghidEventTap)
    }
}

extension DialGesture {
    var rotation: (delta: Int, velocity: Double, isPressed: Bool)? {
        switch self {
        case let .rotation(delta, velocity):
            (delta, velocity, false)
        case let .pressRotation(delta, velocity):
            (delta, velocity, true)
        default:
            nil
        }
    }

    var rotationDelta: Int? {
        rotation?.delta
    }
}
