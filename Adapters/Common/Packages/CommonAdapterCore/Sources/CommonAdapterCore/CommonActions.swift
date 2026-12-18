import Carbon.HIToolbox
import DialAdapterKit
import Foundation
import SFSafeSymbols

extension CommonAdapterHandler {
    static let counterID = "counter.value"
    static let incrementID = "increment"

    struct Shortcut: Sendable {
        let action: DialAdapterAction
        let forward: DialAdapterHostAction
        let backward: DialAdapterHostAction
        var click: DialAdapterHostAction?

        func handle(_ event: DialAdapterEvent) -> DialAdapterResponse {
            let command: DialAdapterHostAction
            switch event {
            case let .rotation(delta, _, _, _) where delta != 0:
                command = delta > 0 ? forward : backward
            case .click:
                guard let click else { return .acknowledged }
                command = click
            default: return .acknowledged
            }
            return .handled(.init(haptic: .detent, hostAction: command, feedback: .symbol))
        }
    }

    private static func chord(_ keyCode: Int, _ modifiers: DialKeyModifiers = []) -> DialAdapterHostAction {
        .keyChord(keyCode: UInt16(keyCode), modifiers: modifiers.rawValue)
    }

    private static func action(
        _ id: String, _ name: String.LocalizationValue, _ symbol: SFSymbol, _ summary: String.LocalizationValue,
        forward: String.LocalizationValue, backward: String.LocalizationValue, click: String.LocalizationValue? = nil,
        configuration: [DialAdapterConfigurationField] = []
    ) -> DialAdapterAction {
        var inputs: [DialActionInputDescription] = [
            .init(
                input: .rotateClockwise,
                title: String(localized: "Rotate clockwise", bundle: .module),
                description: String(localized: forward, bundle: .module)
            ),
            .init(
                input: .rotateCounterclockwise,
                title: String(localized: "Rotate counterclockwise", bundle: .module),
                description: String(localized: backward, bundle: .module)
            )
        ]
        if let click {
            inputs.append(.init(
                input: .click,
                title: String(localized: "Click", bundle: .module),
                description: String(localized: click, bundle: .module)
            ))
        }
        return .init(
            id: id,
            name: String(localized: name, bundle: .module),
            symbol: symbol,
            inputDescriptions: inputs,
            description: String(localized: summary, bundle: .module),
            configuration: configuration,
            rotationMode: .stepped
        )
    }

    static let shortcuts: [Shortcut] = [
        .init(
            action: action(
                "view.zoom",
                "Zoom",
                .plusMagnifyingglass,
                "⌘− / ⌘+ · Click for ⌘0",
                forward: "Zoom in.",
                backward: "Zoom out.",
                click: "Reset zoom."
            ),
            forward: chord(kVK_ANSI_Equal, .command), backward: chord(kVK_ANSI_Minus, .command),
            click: chord(kVK_ANSI_0, .command)
        ),
        .init(
            action: action(
                "edit.history",
                "Undo / Redo",
                .arrowUturnBackward,
                "⌘Z / ⇧⌘Z",
                forward: "Redo the last change.",
                backward: "Undo the last change."
            ),
            forward: chord(kVK_ANSI_Z, [.shift, .command]), backward: chord(kVK_ANSI_Z, .command)
        ),
        .init(
            action: action(
                "navigation.tabs",
                "Switch Tabs",
                .squareOnSquare,
                "⇧⌃Tab / ⌃Tab",
                forward: "Select the next tab.",
                backward: "Select the previous tab."
            ),
            forward: chord(kVK_Tab, .control), backward: chord(kVK_Tab, [.shift, .control])
        ),
        .init(
            action: action(
                "navigation.pages",
                "Page Up / Down",
                .docText,
                "Page Up / Page Down",
                forward: "Move down one page.",
                backward: "Move up one page."
            ),
            forward: chord(kVK_PageDown), backward: chord(kVK_PageUp)
        )
    ]

    public static let metadata = DialAdapterMetadata(
        identifier: "d.iota.Dial.CommonAdapter",
        name: String(localized: "The Phonebook", bundle: .module),
        version: "0.1.0",
        symbol: .bookClosed,
        description: String(localized: "Count, zoom, undo and redo, switch tabs, or turn pages.", bundle: .module),
        actions: [
            action(
                counterID,
                "Counter",
                .number,
                "Turn to count · Click to reset",
                forward: "Add the configured increment.",
                backward: "Subtract the configured increment.",
                click: "Reset the counter to zero.",
                configuration: [
                    .init(
                        id: incrementID,
                        name: String(localized: "Increment", bundle: .module),
                        kind: .number(defaultValue: 1, range: 1 ... 100, step: 1)
                    )
                ]
            )
        ] + shortcuts.map(\.action)
    )
}
