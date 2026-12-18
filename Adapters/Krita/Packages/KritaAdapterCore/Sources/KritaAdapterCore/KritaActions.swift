import DialAdapterKit
import Foundation
import SFSafeSymbols

enum KritaAction: String {
    case color = "foreground.color"
    case tool = "tool.primary"
    case brush = "brush.size"
    case brushParameters = "brush.parameters"
    case canvasRotation = "canvas.rotation"
}

public extension KritaAdapterHandler {
    static let metadata = DialAdapterMetadata(
        identifier: "d.iota.Dial.KritaAdapter",
        name: String(localized: "Krita"),
        version: "0.1.0",
        symbol: .paintpaletteFill,
        description: String(localized: "Adjust colors, brush parameters, tools, and the canvas through Dial Bridge."),
        applicationCompatibility: .whitelist(["org.krita", "org.kde.krita"]),
        link: URL(string: "https://docs.krita.org/en/user_manual/python_scripting/install_custom_python_plugin.html"),
        actions: [
            .init(
                id: KritaAction.color.rawValue,
                name: String(localized: "Foreground Color"),
                symbol: .paintpaletteFill,
                inputDescriptions: [
                    .init(input: .rotate, title: String(localized: "Rotate"), description: String(localized: "Turn clockwise to increase the selected channel, counterclockwise to decrease it.")),
                    .init(input: .click, title: String(localized: "Click"), description: String(localized: "Select the next color channel.")),
                    .init(input: .pressRotateClockwise, title: String(localized: "Press and rotate"), description: String(localized: "Adjust the selected channel at one tenth of the normal speed."))
                ],
                configuration: [
                    .init(id: "space", name: String(localized: "Color space"), kind: .choice(defaultValue: HubColor.Space.hsb.rawValue, options: HubColor.Space.allCases.map(\.rawValue))),
                    .init(id: "compare", name: String(localized: "Compare with original"), kind: .toggle(defaultValue: true)),
                    .init(id: "alpha", name: String(localized: "Include alpha channel"), kind: .toggle(defaultValue: false))
                ],
                rotationMode: .coalesced
            ),
            .init(
                id: KritaAction.tool.rawValue,
                name: String(localized: "Current Tool Size"),
                symbol: .sliderHorizontal3,
                inputDescriptions: [
                    .init(input: .rotateClockwise, title: String(localized: "Rotate clockwise"), description: String(localized: "Increase size by one Krita step per detent on supported tools.")),
                    .init(input: .rotateCounterclockwise, title: String(localized: "Rotate counterclockwise"), description: String(localized: "Decrease size by one Krita step per detent."))
                ],
                rotationMode: .stepped
            ),
            .init(
                id: KritaAction.brush.rawValue,
                name: String(localized: "Brush Size"),
                symbol: .paintbrushFill,
                inputDescriptions: [
                    .init(input: .rotate, title: String(localized: "Rotate"), description: String(localized: "Turn clockwise to enlarge the brush, counterclockwise to shrink it.")),
                    .init(input: .pressRotateClockwise, title: String(localized: "Press and rotate"), description: String(localized: "Adjust brush size in tenths of a pixel."))
                ],
                rotationMode: .coalesced
            ),
            .init(
                id: KritaAction.brushParameters.rawValue,
                name: String(localized: "Brush Parameters"),
                symbol: .paintbrushFill,
                inputDescriptions: [
                    .init(input: .rotate, title: String(localized: "Rotate"), description: String(localized: "Adjust the selected brush size, opacity, or flow.")),
                    .init(input: .click, title: String(localized: "Click"), description: String(localized: "Select the next brush parameter without changing it.")),
                    .init(input: .pressRotateClockwise, title: String(localized: "Press and rotate"), description: String(localized: "Adjust the selected parameter at one tenth of the normal speed."))
                ],
                rotationMode: .coalesced
            ),
            .init(
                id: KritaAction.canvasRotation.rawValue,
                name: String(localized: "Canvas Rotation"),
                symbol: .rotateRightFill,
                inputDescriptions: [
                    .init(input: .rotate, title: String(localized: "Rotate"), description: String(localized: "Rotate the canvas clockwise or counterclockwise.")),
                    .init(input: .click, title: String(localized: "Click"), description: String(localized: "Reset the canvas rotation to zero degrees.")),
                    .init(input: .pressRotateClockwise, title: String(localized: "Press and rotate"), description: String(localized: "Rotate the canvas in tenths of a degree."))
                ],
                rotationMode: .coalesced
            )
        ]
    )
}
