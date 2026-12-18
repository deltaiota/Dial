import AppKit
import DialAdapterKit

@MainActor
enum SystemKeyController {
    static func perform(_ hostAction: DialAdapterHostAction) {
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

    /// System keys are a compatibility fallback. One key per incoming gesture avoids
    /// turning a high-resolution rotation delta into a burst of key events.
    static func performBrightnessKey(_ gesture: DialGesture) {
        guard let delta = gesture.rotationDelta, delta != 0 else { return }
        postAuxiliaryKey(delta > 0 ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN)
    }

    static func toggleKeyboardIllumination() {
        postAuxiliaryKey(NX_KEYTYPE_ILLUMINATION_TOGGLE)
    }

    static func sendMediaKey(_ command: MediaCommand) {
        switch command {
        case .toggle: postAuxiliaryKey(NX_KEYTYPE_PLAY)
        case .next: postAuxiliaryKey(NX_KEYTYPE_NEXT)
        case .previous: postAuxiliaryKey(NX_KEYTYPE_PREVIOUS)
        }
    }

    static func performKeyboard(
        _ gesture: DialGesture,
        configuration: DialAction.KeyboardConfiguration
    ) -> Bool {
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

        guard let chord else { return false }
        for _ in 0 ..< repetitions {
            postKey(CGKeyCode(chord.keyCode), flags: chord.modifiers.cgEventFlags)
        }
        return true
    }

    static func repeatRotation(_ delta: Int, action: () -> Void) {
        for _ in 0 ..< abs(delta) {
            action()
        }
    }

    static func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = []) {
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

    static func postModifier(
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

    static func postAuxiliaryKey(_ key: Int32) {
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
