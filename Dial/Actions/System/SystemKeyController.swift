import AppKit
import Carbon.HIToolbox
import DialAdapterKit

@MainActor
enum SystemKeyController {
    static func perform(_ hostAction: DialAdapterHostAction, targeting pid: pid_t) -> Bool {
        guard CGPreflightPostEventAccess() else { return false }
        switch hostAction {
        case let .keyChord(keyCode, modifiers):
            let flags = DialKeyModifiers(rawValue: modifiers)
            if EditHistoryController.Command(hostAction) != nil {
                // Editors without a native menu may handle shortcuts only on the normal key event path.
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
                return sendChord(keyCode, modifiers: flags) { $0.post(tap: .cghidEventTap) }
            }
            return sendChord(keyCode, modifiers: flags) { $0.postToPid(pid) }
        case let .auxiliaryKey(key):
            postAuxiliaryKey(key)
            return true
        }
    }

    /// Some editors track flagsChanged separately from keyDown.
    static func sendChord(_ key: CGKeyCode, modifiers: DialKeyModifiers, post: (CGEvent) -> Void) -> Bool {
        guard let source = CGEventSource(stateID: .privateState) else { return false }
        var flags: CGEventFlags = []
        func send(_ code: CGKeyCode, down: Bool) -> Bool {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return false }
            event.flags = flags
            post(event)
            return true
        }
        defer {
            for (_, code, flag) in DialKeyModifiers.keys.reversed() where flags.contains(flag) {
                flags.remove(flag)
                _ = send(CGKeyCode(code), down: false)
            }
        }
        for (modifier, code, flag) in DialKeyModifiers.keys where modifiers.contains(modifier) {
            flags.insert(flag)
            guard send(CGKeyCode(code), down: true) else { return false }
        }
        return send(key, down: true) && send(key, down: false)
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

private extension DialKeyModifiers {
    static let keys: [(DialKeyModifiers, Int, CGEventFlags)] = [
        (.command, kVK_Command, .maskCommand), (.shift, kVK_Shift, .maskShift),
        (.control, kVK_Control, .maskControl), (.option, kVK_Option, .maskAlternate),
        (.function, kVK_Function, .maskSecondaryFn)
    ]

    var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        for (modifier, _, flag) in Self.keys where contains(modifier) { flags.insert(flag) }
        return flags
    }
}
