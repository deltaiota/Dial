import ApplicationServices
import Carbon.HIToolbox
import DialAdapterKit
import Foundation

/// Use the target's Edit menu instead of assuming that posting a key performed an edit.
actor EditHistoryController {
    enum Command: Equatable, Sendable {
        case undo, redo

        init?(_ action: DialAdapterHostAction) {
            guard case let .keyChord(key, flags) = action, key == kVK_ANSI_Z else { return nil }
            switch DialKeyModifiers(rawValue: flags) {
            case .command: self = .undo
            case [.command, .shift]: self = .redo
            default: return nil
            }
        }

        init?(character: String?, virtualKey: Int?, modifiers: Int) {
            if let character, !character.isEmpty {
                guard character.lowercased() == "z" else { return nil }
            } else if virtualKey != kVK_ANSI_Z { return nil }
            // AX encodes Command as the absence of the noCommand bit.
            switch modifiers {
            case 0: self = .undo
            case Int(AXMenuItemModifiers.shift.rawValue): self = .redo
            default: return nil
            }
        }
    }

    enum Result: Sendable {
        case performed, disabled, noMenuItem, failed, cancelled
    }

    private var lastMenu: (pid: pid_t, menu: AXUIElement)?
    private static let timeout: Float = 0.2
    private static let attributes = [
        kAXMenuItemCmdCharAttribute, kAXMenuItemCmdVirtualKeyAttribute,
        kAXMenuItemCmdModifiersAttribute, kAXEnabledAttribute
    ]

    func perform(_ command: Command, in pid: pid_t, ifCurrent: @MainActor @Sendable () -> Bool) async -> Result {
        let item: Item
        do {
            guard let match = try find(command, in: pid) else { return .noMenuItem }
            item = match
        } catch {
            lastMenu = nil
            return .failed
        }
        guard await ifCurrent() else { return .cancelled }
        guard item.enabled else { return .disabled }
        // A timeout may mean that the edit already happened. Never issue the key as a retry.
        let result = AXUIElementPerformAction(item.element, kAXPressAction as CFString)
        return result == .success ? .performed : .failed
    }

    private struct Item {
        let element: AXUIElement
        let enabled: Bool
    }

    private func find(_ command: Command, in pid: pid_t) throws -> Item? {
        if let lastMenu, lastMenu.pid == pid, let item = try find(command, in: lastMenu.menu) { return item }
        lastMenu = nil
        let app = AXUIElementCreateApplication(pid)
        guard let bar: AXUIElement = try attribute(kAXMenuBarAttribute, of: app) else { return nil }
        for heading in try children(of: bar) {
            guard let menu = try children(of: heading).first, let item = try find(command, in: menu) else { continue }
            lastMenu = (pid, menu)
            return item
        }
        return nil
    }

    private func find(_ command: Command, in menu: AXUIElement) throws -> Item? {
        for element in try children(of: menu) {
            AXUIElementSetMessagingTimeout(element, Self.timeout)
            var values: CFArray?
            let result = AXUIElementCopyMultipleAttributeValues(element, Self.attributes as CFArray, [], &values)
            if result == .cannotComplete { throw LookupError.timeout }
            guard let attributes = values as? [Any], attributes.count == Self.attributes.count,
                  let modifiers = attributes[2] as? Int,
                  Command(character: attributes[0] as? String, virtualKey: attributes[1] as? Int, modifiers: modifiers) == command,
                  let enabled = attributes[3] as? Bool else { continue }
            return Item(element: element, enabled: enabled)
        }
        return nil
    }

    private enum LookupError: Error { case timeout }

    private func children(of element: AXUIElement) throws -> [AXUIElement] {
        try attribute(kAXChildrenAttribute, of: element) ?? []
    }

    private func attribute<Value>(_ name: String, of element: AXUIElement) throws -> Value? {
        AXUIElementSetMessagingTimeout(element, Self.timeout)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        if result == .cannotComplete { throw LookupError.timeout }
        return value as? Value
    }
}
