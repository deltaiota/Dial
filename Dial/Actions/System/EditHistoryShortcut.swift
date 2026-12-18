import Carbon.HIToolbox
import CoreGraphics
import DialAdapterKit
import Foundation

/// An editor's focused key handler and its app-wide Edit menu can own different undo stacks.
struct EditHistoryShortcut {
    let flags: CGEventFlags
    let count: UInt
    let timestamp: UInt64

    init?(_ action: DialAdapterHostAction, event: DialAdapterEvent, mode: DialAdapterRotationMode) {
        guard case let .keyChord(key, modifiers) = action, key == kVK_ANSI_Z else { return nil }
        switch DialKeyModifiers(rawValue: modifiers) {
        case .command: self.flags = .maskCommand
        case [.command, .shift]: self.flags = [.maskCommand, .maskShift]
        default: return nil
        }
        if mode == .stepped, case let .rotation(delta, _, _, _) = event {
            self.count = delta.magnitude
        } else {
            self.count = 1
        }
        self.timestamp = event.timestamp
    }

    @MainActor
    func dispatch(
        now: () -> UInt64 = { DispatchTime.now().uptimeNanoseconds },
        isCurrent: () -> Bool,
        post: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    ) -> Bool {
        // Don't replay old edits after a stalled XPC request or after the user has switched apps.
        guard count > 0 else { return false }
        for _ in 0 ..< count {
            guard now() &- timestamp <= 250_000_000, isCurrent(), SystemKeyController.sendKey(CGKeyCode(kVK_ANSI_Z), flags: flags, post: post) else { return false }
        }
        return true
    }
}
