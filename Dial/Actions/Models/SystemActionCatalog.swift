import DialAdapterKit
import Foundation
import SFSafeSymbols
import TranslateKit

nonisolated enum SystemActionCatalog {
    static let scrollID = UUID(uuidString: "9E0BE888-B5AE-4C3E-891C-1586629A374D")!
    static let volumeID = UUID(uuidString: "E744E397-DA81-416C-AF85-872C8CD80CBC")!
    static let brightnessID = UUID(uuidString: "988840A7-FD62-445B-99DE-8E179C03B12C")!
    static let adjustUnderCursorID = UUID(uuidString: "25781864-EFF6-480D-9E9B-7641A17D9729")!
    static let mediaID = UUID(uuidString: "51E48576-2170-4029-B81F-6B8C6B4D6386")!
    static let missionControlID = UUID(uuidString: "BB756843-77D6-4301-9850-A4B12996D264")!

    static let defaults: [DialAction] = [
        .init(
            id: scrollID,
            name: #tk("Scroll"),
            symbol: .arrowUpAndDown,
            kind: .scroll(.init()),
            inputDescriptions: [
                .init(input: .rotateClockwise, title: #tk("Rotate clockwise"), description: #tk("Scroll down.")),
                .init(input: .rotateCounterclockwise, title: #tk("Rotate counterclockwise"), description: #tk("Scroll up.")),
                .init(
                    input: .pressRotateClockwise,
                    title: #tk("Press and rotate clockwise"),
                    description: #tk("Move content to the right.")
                ),
                .init(
                    input: .pressRotateCounterclockwise,
                    title: #tk("Press and rotate counterclockwise"),
                    description: #tk("Move content to the left.")
                ),
                .init(input: .click, title: #tk("Click"), description: #tk("Perform a middle click."))
            ]
        ),
        .init(
            id: volumeID,
            name: #tk("Volume"),
            symbol: .speakerWave2Fill,
            kind: .volume,
            inputDescriptions: [
                .init(input: .rotateClockwise, title: #tk("Rotate clockwise"), description: #tk("Raise the system volume.")),
                .init(input: .rotateCounterclockwise, title: #tk("Rotate counterclockwise"), description: #tk("Lower the system volume.")),
                .init(input: .pressRotateClockwise, title: #tk("Press and rotate clockwise"), description: #tk("Raise the volume in smaller increments.")),
                .init(input: .pressRotateCounterclockwise, title: #tk("Press and rotate counterclockwise"), description: #tk("Lower the volume in smaller increments.")),
                .init(input: .click, title: #tk("Click"), description: #tk("Toggle mute."))
            ]
        ),
        .init(
            id: brightnessID,
            name: #tk("Brightness"),
            symbol: .sunMaxFill,
            kind: .brightness,
            inputDescriptions: [
                .init(input: .rotateClockwise, title: #tk("Rotate clockwise"), description: #tk("Raise the display brightness.")),
                .init(input: .rotateCounterclockwise, title: #tk("Rotate counterclockwise"), description: #tk("Lower the display brightness.")),
                .init(input: .pressRotateClockwise, title: #tk("Press and rotate clockwise"), description: #tk("Raise the display brightness in smaller increments.")),
                .init(input: .pressRotateCounterclockwise, title: #tk("Press and rotate counterclockwise"), description: #tk("Lower the display brightness in smaller increments.")),
                .init(input: .click, title: #tk("Click"), description: #tk("Toggle keyboard illumination."))
            ]
        ),
        .init(
            id: adjustUnderCursorID,
            name: #tk("Adjust Under Cursor"),
            symbol: .sliderHorizontal3,
            kind: .adjustUnderCursor,
            inputDescriptions: [
                .init(input: .rotateClockwise, title: #tk("Rotate clockwise"), description: #tk("Increase the slider under the cursor.")),
                .init(input: .rotateCounterclockwise, title: #tk("Rotate counterclockwise"), description: #tk("Decrease the slider under the cursor.")),
                .init(input: .pressRotateClockwise, title: #tk("Press and rotate clockwise"), description: #tk("Increase the slider under the cursor in smaller increments.")),
                .init(input: .pressRotateCounterclockwise, title: #tk("Press and rotate counterclockwise"), description: #tk("Decrease the slider under the cursor in smaller increments."))
            ]
        ),
        .init(
            id: mediaID,
            name: #tk("Media"),
            symbol: .playpauseFill,
            kind: .media,
            inputDescriptions: [
                .init(input: .rotateClockwise, title: #tk("Rotate clockwise"), description: #tk("Seek forward in Music or QuickTime Player. Turn faster to skip further.")),
                .init(input: .rotateCounterclockwise, title: #tk("Rotate counterclockwise"), description: #tk("Seek backward in Music or QuickTime Player.")),
                .init(input: .pressRotateClockwise, title: #tk("Press and rotate clockwise"), description: #tk("Skip to the next track per detent in Music or with media keys.")),
                .init(input: .pressRotateCounterclockwise, title: #tk("Press and rotate counterclockwise"), description: #tk("Skip to the previous track per detent in Music or with media keys.")),
                .init(input: .click, title: #tk("Click"), description: #tk("Play or pause media.")),
                .init(input: .doubleClick, title: #tk("Double click"), description: #tk("Skip to the next track in Music or with media keys."))
            ]
        ),
        .init(
            id: missionControlID,
            name: #tk("Applications"),
            symbol: .squareOnSquare,
            kind: .missionControl,
            inputDescriptions: [
                .init(input: .rotateClockwise, title: #tk("Rotate clockwise"), description: #tk("Switch to the next application.")),
                .init(input: .rotateCounterclockwise, title: #tk("Rotate counterclockwise"), description: #tk("Switch to the previous application.")),
                .init(input: .pressRotateClockwise, title: #tk("Press and rotate clockwise"), description: #tk("Open the application switcher and move forward.")),
                .init(input: .pressRotateCounterclockwise, title: #tk("Press and rotate counterclockwise"), description: #tk("Open the application switcher and move backward.")),
                .init(input: .click, title: #tk("Click"), description: #tk("Show the next visible window of the current application.")),
                .init(input: .doubleClick, title: #tk("Double click"), description: #tk("Show the previous visible window of the current application."))
            ]
        )
    ]

    static func refreshingLocalizedText(in actions: [DialAction]) -> [DialAction] {
        var actions = actions
        for index in actions.indices {
            if actions[index].isCustomShortcut {
                actions[index].inputDescriptions = DialAction.shortcutInputDescriptions
            } else if let builtin = defaults.first(where: { $0.id == actions[index].id }) {
                actions[index].name = builtin.name
                actions[index].inputDescriptions = builtin.inputDescriptions
            }
        }
        return actions
    }
}
