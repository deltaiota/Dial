import AppKit
import DialAdapterKit
import Foundation

@MainActor
final class SystemActionExecutor {
    func perform(_ gesture: DialGesture, for action: DialAction) {
        switch action.kind {
        case let .scroll(configuration):
            performScroll(gesture, configuration: configuration)
        case .volume:
            performVolume(gesture)
        case .brightness:
            performBrightness(gesture)
        case .media:
            performMedia(gesture)
        case .missionControl:
            performMissionControl(gesture)
        case let .keyboard(configuration):
            performKeyboard(gesture, configuration: configuration)
        case .adapter:
            break
        case .none:
            break
        }
    }

    func cancelAll() {}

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
        configuration: DialAction.ScrollConfiguration
    ) {
        guard let delta = gesture.rotationDelta else {
            if gesture == .click {
                postMouseClick(.center)
            }
            return
        }

        let units: CGScrollEventUnit
        let value: Int32
        switch configuration.mode {
        case .continuous:
            units = .pixel
            value = Int32(clamping: delta * configuration.pointsPerStep)
        case .stepped:
            units = .line
            value = Int32(clamping: delta)
        }

        let vertical = configuration.axis == .vertical ? -value : 0
        let horizontal = configuration.axis == .horizontal ? value : 0
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: units,
            wheelCount: 2,
            wheel1: vertical,
            wheel2: horizontal,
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

    private func performMissionControl(_ gesture: DialGesture) {
        if let delta = gesture.rotationDelta {
            repeatRotation(delta) {
                postKey(0x30, flags: delta > 0 ? .maskCommand : [.maskCommand, .maskShift])
            }
        } else if gesture == .click {
            postKey(0x24)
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
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else {
            return
        }

        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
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
    var rotationDelta: Int? {
        switch self {
        case let .rotation(delta, _), let .pressRotation(delta, _):
            delta
        default:
            nil
        }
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
