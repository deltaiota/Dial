import AppKit
import DialAdapterKit
import Foundation

@MainActor
final class SystemActionExecutor {
    private let device: SurfaceDialDevice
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
    private lazy var applications = ApplicationsActionController(
        postKey: { [weak self] keyCode, flags in
            self?.postKey(keyCode, flags: flags)
        },
        postModifier: { [weak self] keyCode, isDown, flags in
            self?.postModifier(keyCode, isDown: isDown, flags: flags)
        }
    )

    init(device: SurfaceDialDevice = .shared) {
        self.device = device
    }

    func perform(_ gesture: DialGesture, for action: DialAction, hapticsEnabled: Bool) {
        if hapticsEnabled, action.rotationInputMode == .stepped, gesture.rotationDelta != nil {
            device.playSteppedHaptic()
        }
        switch action.kind {
        case let .scroll(configuration):
            performScroll(gesture, configuration: configuration, hapticsEnabled: hapticsEnabled)
        case .volume:
            scrollMomentum.cancel()
            performVolume(gesture)
        case .brightness:
            scrollMomentum.cancel()
            performBrightness(gesture)
        case .media:
            scrollMomentum.cancel()
            performMedia(gesture)
        case .missionControl:
            scrollMomentum.cancel()
            applications.perform(gesture)
        case let .keyboard(configuration):
            scrollMomentum.cancel()
            performKeyboard(gesture, configuration: configuration)
        case .adapter, .none:
            scrollMomentum.cancel()
        }
    }

    func cancelAll() {
        scrollMomentum.cancel()
        applications.cancel()
    }

    func perform(_ hostAction: DialAdapterHostAction) {
        switch hostAction {
        case let .keyChord(keyCode, modifiers):
            postKey(
                CGKeyCode(keyCode),
                flags: KeyChord.Modifiers(rawValue: modifiers).cgEventFlags
            )
        case let .auxiliaryKey(key):
            postAuxiliaryKey(key)
        }
    }

    private func performScroll(
        _ gesture: DialGesture,
        configuration: DialAction.ScrollConfiguration,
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
        switch configuration.mode {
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

    private func performVolume(_ gesture: DialGesture) {
        if let delta = gesture.rotationDelta {
            repeatRotation(delta) {
                postAuxiliaryKey(delta > 0 ? NX_KEYTYPE_SOUND_UP : NX_KEYTYPE_SOUND_DOWN)
            }
        } else if gesture == .click {
            postAuxiliaryKey(NX_KEYTYPE_MUTE)
        }
    }

    private func performBrightness(_ gesture: DialGesture) {
        if let delta = gesture.rotationDelta {
            repeatRotation(delta) {
                postAuxiliaryKey(delta > 0 ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN)
            }
        } else if gesture == .click {
            postAuxiliaryKey(NX_KEYTYPE_ILLUMINATION_TOGGLE)
        }
    }

    private func performMedia(_ gesture: DialGesture) {
        if let delta = gesture.rotationDelta {
            repeatRotation(delta) {
                postKey(delta > 0 ? 0x7C : 0x7B)
            }
        } else if gesture == .click {
            postAuxiliaryKey(NX_KEYTYPE_PLAY)
        } else if gesture == .doubleClick {
            postAuxiliaryKey(NX_KEYTYPE_NEXT)
        }
    }

    private func performKeyboard(
        _ gesture: DialGesture,
        configuration: DialAction.KeyboardConfiguration
    ) {
        let chord: KeyChord?
        let repetitions: Int
        switch gesture {
        case let .rotation(delta, _):
            chord = delta > 0 ? configuration.clockwise : configuration.counterclockwise
            repetitions = abs(delta)
        case let .pressRotation(delta, _):
            chord = delta > 0 ? configuration.pressClockwise : configuration.pressCounterclockwise
            repetitions = abs(delta)
        case .click:
            chord = configuration.press
            repetitions = 1
        case .doubleClick:
            chord = configuration.doublePress
            repetitions = 1
        default:
            chord = nil
            repetitions = 0
        }

        if let chord {
            for _ in 0 ..< repetitions {
                postKey(CGKeyCode(chord.keyCode), flags: chord.modifiers.cgEventFlags)
            }
        }
    }

    private func repeatRotation(_ delta: Int, action: () -> Void) {
        for _ in 0 ..< abs(delta) {
            action()
        }
    }

    private func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = []) {
        /// A fresh source per edge matches the last proven Mission controller's
        /// Command-Tab sequence; do not consolidate these events onto one source.
        func post(isDown: Bool) {
            guard let source = CGEventSource(stateID: .hidSystemState),
                  let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown)
            else {
                return
            }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }

        post(isDown: true)
        post(isDown: false)
    }

    private func postModifier(
        _ keyCode: CGKeyCode,
        isDown: Bool,
        flags: CGEventFlags
    ) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown)
        else {
            return
        }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }

    private func postAuxiliaryKey(_ key: Int32) {
        func post(isDown: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: UInt(isDown ? 0xA00 : 0xB00))
            let data = Int((key << 16) | (isDown ? 0xA00 : 0xB00))
            NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data,
                data2: -1
            )?.cgEvent?.post(tap: .cghidEventTap)
        }

        post(isDown: true)
        post(isDown: false)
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

private extension DialGesture {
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

private extension KeyChord.Modifiers {
    var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if contains(.command) { flags.insert(.maskCommand) }
        if contains(.control) { flags.insert(.maskControl) }
        if contains(.option) { flags.insert(.maskAlternate) }
        if contains(.shift) { flags.insert(.maskShift) }
        if contains(.function) { flags.insert(.maskSecondaryFn) }
        return flags
    }
}
