import Carbon.HIToolbox
import DialAdapterKit
import Foundation
import SFSafeSymbols

extension CommonAdapterHandler {
    static let counterID = "counter.value"
    static let incrementID = "increment"

    struct Command: Sendable {
        let action: DialAdapterAction
        let output: DialAdapterOutput
    }

    struct Shortcut: Sendable {
        let action: DialAdapterAction
        let forward: DialAdapterOutput
        let backward: DialAdapterOutput
        var click: DialAdapterOutput?

        func handle(_ event: DialAdapterEvent) -> DialAdapterResponse {
            let command: DialAdapterOutput
            switch event {
            case let .rotation(delta, _, _, _) where delta != 0:
                command = delta > 0 ? forward : backward
            case .click:
                guard let click else { return .acknowledged }
                command = click
            default: return .acknowledged
            }
            return .handled(command)
        }
    }

    private static func chord(_ keyCode: Int, _ modifiers: DialKeyModifiers = [], symbol: DialAdapterChoice? = nil) -> DialAdapterOutput {
        .init(
            haptic: .detent,
            hostAction: .keyChord(keyCode: UInt16(keyCode), modifiers: modifiers.rawValue),
            feedback: .symbol,
            symbolOverride: symbol
        )
    }

    private static func command(
        _ id: String,
        _ name: String.LocalizationValue,
        _ symbol: SFSymbol,
        _ description: String.LocalizationValue,
        keyCode: Int,
        modifiers: DialKeyModifiers,
        dismissal: DialAdapterCommandDismissal = .dismiss
    ) -> Command {
        let localizedName = String(localized: name, bundle: .module)
        return .init(
            action: .command(
                id: id,
                name: localizedName,
                symbol: symbol,
                description: String(localized: description, bundle: .module),
                commandDismissal: dismissal
            ),
            output: .init(
                haptic: .confirmation,
                hostAction: .keyChord(keyCode: UInt16(keyCode), modifiers: modifiers.rawValue),
                feedback: .symbol,
                symbolOverride: .init(name: localizedName, symbol: symbol)
            )
        )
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

    static let commands: [Command] = [
        command(
            "edit.undo",
            "Undo",
            .arrowUturnBackward,
            "Undo the last change.",
            keyCode: kVK_ANSI_Z,
            modifiers: .command,
            dismissal: .keepOpen
        ),
        command(
            "edit.redo",
            "Redo",
            .arrowUturnForward,
            "Redo the last change.",
            keyCode: kVK_ANSI_Z,
            modifiers: [.shift, .command],
            dismissal: .keepOpen
        ),
        command(
            "file.save",
            "Save",
            .squareAndArrowDown,
            "Save the current document.",
            keyCode: kVK_ANSI_S,
            modifiers: .command
        ),
        command(
            "view.zoom-in",
            "Zoom In",
            .plusMagnifyingglass,
            "Zoom in.",
            keyCode: kVK_ANSI_Equal,
            modifiers: .command,
            dismissal: .keepOpen
        ),
        command(
            "view.zoom-out",
            "Zoom Out",
            .minusMagnifyingglass,
            "Zoom out.",
            keyCode: kVK_ANSI_Minus,
            modifiers: .command,
            dismissal: .keepOpen
        ),
        command(
            "system.screenshot",
            "Screenshot",
            .cameraViewfinder,
            "Open the screenshot controls.",
            keyCode: kVK_ANSI_5,
            modifiers: [.shift, .command]
        )
    ]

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
            forward: chord(kVK_ANSI_Z, [.shift, .command], symbol: .init(
                name: String(localized: "Redo", bundle: .module), symbol: .arrowUturnForward
            )),
            backward: chord(kVK_ANSI_Z, .command, symbol: .init(
                name: String(localized: "Undo", bundle: .module), symbol: .arrowUturnBackward
            ))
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
        developer: "deltaiota",
        symbol: .bookClosed,
        description: String(localized: "Count, edit, save, navigate, or capture the screen.", bundle: .module),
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
        ] + shortcuts.map(\.action) + commands.map(\.action)
    )
}
