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
        name: String(localized: "Krita", bundle: .module),
        version: "0.1.0",
        developer: "deltaiota",
        symbol: .paintpaletteFill,
        description: String(localized: "Adjust colors, brush parameters, tools, and the canvas through Dial Bridge.", bundle: .module),
        applicationCompatibility: .whitelist(["org.krita", "org.kde.krita"]),
        link: URL(string: "https://docs.krita.org/en/user_manual/python_scripting/install_custom_python_plugin.html"),
        actions: [
            .init(
                id: KritaAction.color.rawValue,
                name: String(localized: "Foreground Color", bundle: .module),
                symbol: .paintpaletteFill,
                inputDescriptions: [
                    .init(input: .rotate, title: String(localized: "Rotate", bundle: .module), description: String(localized: "Turn clockwise to increase the selected channel, counterclockwise to decrease it.", bundle: .module)),
                    .init(input: .click, title: String(localized: "Click", bundle: .module), description: String(localized: "Select the next color channel.", bundle: .module)),
                    .init(input: .pressRotateClockwise, title: String(localized: "Press and rotate", bundle: .module), description: String(localized: "Adjust the selected channel at one tenth of the normal speed.", bundle: .module))
                ],
                configuration: [
                    .init(id: "space", name: String(localized: "Color space", bundle: .module), kind: .choice(defaultValue: HUDColor.Space.hsb.rawValue, options: HUDColor.Space.allCases.map(\.rawValue))),
                    .init(id: "compare", name: String(localized: "Compare with original", bundle: .module), kind: .toggle(defaultValue: true)),
                    .init(id: "alpha", name: String(localized: "Include alpha channel", bundle: .module), kind: .toggle(defaultValue: false))
                ],
                rotationMode: .coalesced
            ),
            .init(
                id: KritaAction.tool.rawValue,
                name: String(localized: "Current Tool Size", bundle: .module),
                symbol: .sliderHorizontal3,
                inputDescriptions: [
                    .init(input: .rotateClockwise, title: String(localized: "Rotate clockwise", bundle: .module), description: String(localized: "Increase size by one Krita step per detent on supported tools.", bundle: .module)),
                    .init(input: .rotateCounterclockwise, title: String(localized: "Rotate counterclockwise", bundle: .module), description: String(localized: "Decrease size by one Krita step per detent.", bundle: .module))
                ],
                rotationMode: .stepped
            ),
            .init(
                id: KritaAction.brush.rawValue,
                name: String(localized: "Brush Size", bundle: .module),
                symbol: .paintbrushFill,
                inputDescriptions: [
                    .init(input: .rotate, title: String(localized: "Rotate", bundle: .module), description: String(localized: "Turn clockwise to enlarge the brush, counterclockwise to shrink it.", bundle: .module)),
                    .init(input: .pressRotateClockwise, title: String(localized: "Press and rotate", bundle: .module), description: String(localized: "Adjust the selected parameter at one tenth of the normal speed.", bundle: .module))
                ],
                rotationMode: .coalesced
            ),
            .init(
                id: KritaAction.brushParameters.rawValue,
                name: String(localized: "Brush Parameters", bundle: .module),
                symbol: .paintbrushFill,
                inputDescriptions: [
                    .init(input: .rotate, title: String(localized: "Rotate", bundle: .module), description: String(localized: "Adjust the selected brush size, opacity, or flow.", bundle: .module)),
                    .init(input: .click, title: String(localized: "Click", bundle: .module), description: String(localized: "Select the next brush parameter without changing it.", bundle: .module)),
                    .init(input: .pressRotateClockwise, title: String(localized: "Press and rotate", bundle: .module), description: String(localized: "Adjust the selected parameter at one tenth of the normal speed.", bundle: .module))
                ],
                rotationMode: .coalesced
            ),
            .init(
                id: KritaAction.canvasRotation.rawValue,
                name: String(localized: "Canvas Rotation", bundle: .module),
                symbol: .rotateRightFill,
                inputDescriptions: [
                    .init(input: .rotate, title: String(localized: "Rotate", bundle: .module), description: String(localized: "Rotate the canvas clockwise or counterclockwise.", bundle: .module)),
                    .init(input: .click, title: String(localized: "Click", bundle: .module), description: String(localized: "Reset the canvas rotation to zero degrees.", bundle: .module)),
                    .init(input: .pressRotateClockwise, title: String(localized: "Press and rotate", bundle: .module), description: String(localized: "Rotate the canvas in tenths of a degree.", bundle: .module))
                ],
                rotationMode: .coalesced
            )
        ]
    )
}
