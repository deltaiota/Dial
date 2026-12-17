import DialAdapterKit
import Foundation
import SFSafeSymbols

enum KritaAction: String {
    case color = "foreground.color"
    case tool = "tool.primary"
    case brush = "brush.size"
}

public extension KritaAdapterHandler {
    static let metadata = DialAdapterMetadata(
        identifier: "d.iota.Dial.KritaAdapter",
        name: String(localized: "Krita"),
        version: "0.1.0",
        symbol: .paintpaletteFill,
        description: String(localized: "Adjust the foreground color, current tool or brush size through Dial Bridge."),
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
            )
        ]
    )
}
