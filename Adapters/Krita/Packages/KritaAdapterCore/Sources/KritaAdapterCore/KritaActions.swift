import DialAdapterKit
import Foundation
import SFSafeSymbols

enum KritaAction: String {
    case color = "foreground.color"
    case tool = "tool.primary"
    case contextual = "tool.contextual"
    case brush = "brush.size"
    case brushParameters = "brush.parameters"
    case canvasRotation = "canvas.rotation"
    case resetCanvasRotation = "canvas.rotation.reset"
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
                id: KritaAction.contextual.rawValue,
                name: String(localized: "Contextual Tool", bundle: .module),
                symbol: .sliderHorizontal3,
                inputDescriptions: [
                    .init(
                        input: .rotate, title: String(localized: "Rotate", bundle: .module),
                        description: String(localized: "Adjust the parameter mapped to the current tool. Pause before switching tools.", bundle: .module)
                    ),
                    .init(
                        input: .pressRotateClockwise, title: String(localized: "Press and rotate", bundle: .module),
                        description: String(localized: "Adjust the held parameter mapped to the current tool, or fine-adjust its normal parameter.", bundle: .module)
                    )
                ],
                configuration: KritaBridge.ContextTool.configuration,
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
            .command(
                id: KritaAction.resetCanvasRotation.rawValue,
                name: String(localized: "Reset Canvas Rotation", bundle: .module),
                symbol: .rotateRightFill,
                description: String(localized: "Reset the canvas rotation to zero degrees.", bundle: .module)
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

private extension KritaBridge.ContextTool {
    static var configuration: [DialAdapterConfigurationField] {
        allCases.flatMap { tool in
            [
                .init(
                    id: "\(tool.rawValue).normal",
                    name: String(localized: "\(tool.localizedName) — Rotate", bundle: .module),
                    kind: .choice(
                        defaultValue: tool.defaultParameter.rawValue,
                        options: KritaBridge.ContextParameter.allCases.map(\.rawValue)
                    ),
                    choiceLabels: KritaBridge.ContextMappingValue.choiceLabels
                ),
                .init(
                    id: "\(tool.rawValue).held",
                    name: String(localized: "\(tool.localizedName) — Press and rotate", bundle: .module),
                    kind: .choice(
                        defaultValue: KritaBridge.ContextMappingValue.fine.rawValue,
                        options: KritaBridge.ContextMappingValue.allCases.map(\.rawValue)
                    ),
                    choiceLabels: KritaBridge.ContextMappingValue.choiceLabels
                )
            ]
        }
    }

    var defaultParameter: KritaBridge.ContextParameter {
        switch self {
        case .brush, .dynamicBrush, .multibrush: .size
        case .fill, .gradient: .opacity
        case .zoom: .zoom
        }
    }

    var localizedName: String {
        switch self {
        case .brush: String(localized: "Freehand Brush", bundle: .module)
        case .dynamicBrush: String(localized: "Dynamic Brush", bundle: .module)
        case .multibrush: String(localized: "Multibrush", bundle: .module)
        case .fill: String(localized: "Fill Tool", bundle: .module)
        case .gradient: String(localized: "Gradient Tool", bundle: .module)
        case .zoom: String(localized: "Zoom Tool", bundle: .module)
        }
    }
}

private extension KritaBridge.ContextMappingValue {
    static var choiceLabels: [String: String] {
        [
            size.rawValue: String(localized: "Brush Size", bundle: .module),
            opacity.rawValue: String(localized: "Opacity", bundle: .module),
            flow.rawValue: String(localized: "Flow", bundle: .module),
            zoom.rawValue: String(localized: "Canvas Zoom", bundle: .module),
            rotation.rawValue: String(localized: "Canvas Rotation", bundle: .module),
            fine.rawValue: String(localized: "Fine adjustment", bundle: .module)
        ]
    }
}
