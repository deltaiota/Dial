import AppKit
import Carbon.HIToolbox
import DialAdapterKit
import TranslateKit

@MainActor
enum SystemKeyController {
    static func perform(
        _ hostAction: DialAdapterHostAction, targeting pid: pid_t,
        event: DialAdapterEvent, mode: DialAdapterRotationMode
    ) -> Bool {
        if let history = EditHistoryShortcut(hostAction, event: event, mode: mode) {
            return history.dispatch(isCurrent: { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid })
        }
        switch hostAction {
        case let .keyChord(keyCode, modifiers):
            return sendChord(keyCode, modifiers: .init(rawValue: modifiers)) { $0.postToPid(pid) }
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
        case let .rotation(delta, _) where delta != 0:
            chord = delta > 0 ? configuration.clockwise : configuration.counterclockwise
            repetitions = abs(delta)
        case let .pressRotation(delta, _) where delta != 0:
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
            guard sendChord(CGKeyCode(chord.keyCode), modifiers: chord.modifiers, post: { $0.post(tap: .cghidEventTap) }) else {
                return false
            }
        }
        return true
    }

    static func recordedChord(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> KeyChord? {
        guard !modifierKeyCodes.contains(keyCode) else { return nil }
        return KeyChord(keyCode: keyCode, modifiers: modifiers(for: modifierFlags))
    }

    private static func modifiers(for modifierFlags: NSEvent.ModifierFlags) -> DialKeyModifiers {
        let flags = modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: DialKeyModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.function) { modifiers.insert(.function) }
        return modifiers
    }

    static func modifierLabel(for flags: NSEvent.ModifierFlags) -> String {
        modifierLabel(modifiers(for: flags))
    }

    private static func modifierLabel(_ modifiers: DialKeyModifiers) -> String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        if modifiers.contains(.function) { result += "fn " }
        return result
    }

    static func displayName(for chord: KeyChord) -> String {
        modifierLabel(chord.modifiers) + (keyNames[chord.keyCode] ?? #tk("Key \(chord.keyCode)"))
    }

    private static let modifierKeyCodes: Set<UInt16> = [
        UInt16(kVK_Command), UInt16(kVK_RightCommand), UInt16(kVK_Shift), UInt16(kVK_RightShift),
        UInt16(kVK_Option), UInt16(kVK_RightOption), UInt16(kVK_Control), UInt16(kVK_RightControl),
        UInt16(kVK_Function), UInt16(kVK_CapsLock)
    ]

    private static let keyNames: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "−", 28: "8",
        29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: #tk("Return"), 37: "L",
        38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M",
        47: ".", 48: #tk("Tab"), 49: #tk("Space"), 50: "`", 51: #tk("Delete"), 53: #tk("Escape"), 65: ".", 67: "*",
        69: "+", 71: #tk("Clear"), 75: "/", 76: #tk("Enter"), 78: "−", 81: "=", 82: "0", 83: "1", 84: "2",
        85: "3", 86: "4", 87: "5", 88: "6", 89: "7", 91: "8", 92: "9", 96: "F5", 97: "F6",
        98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11", 105: "F13", 106: "F16",
        107: "F14", 109: "F10", 111: "F12", 113: "F15", 114: #tk("Help"), 115: #tk("Home"), 116: #tk("Page Up"),
        117: #tk("Forward Delete"), 118: "F4", 119: #tk("End"), 120: "F2", 121: #tk("Page Down"), 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]

    static func repeatRotation(_ delta: Int, action: () -> Void) {
        for _ in 0 ..< abs(delta) {
            action()
        }
    }

    static func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = []) {
        _ = sendKey(keyCode, flags: flags) { $0.post(tap: .cghidEventTap) }
    }

    static func sendKey(_ keyCode: CGKeyCode, flags: CGEventFlags, post: (CGEvent) -> Void) -> Bool {
        /// Command-Tab needs a fresh HID source per edge. Prepare both before sending either.
        func event(down: Bool) -> CGEvent? {
            guard let source = CGEventSource(stateID: .hidSystemState) else { return nil }
            return CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
        }
        guard let down = event(down: true), let up = event(down: false) else { return false }
        down.flags = flags
        up.flags = flags
        post(down)
        post(up)
        return true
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
}
