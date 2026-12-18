import DialAdapterKit
import Foundation
import SFSafeSymbols

extension CounterAdapterHandler {
    static let actionID = "counter.value"
    static let incrementConfigurationID = "increment"

    public static let metadata = DialAdapterMetadata(
        identifier: "com.example.Dial.CounterAdapter",
        name: String(localized: "Counter", bundle: .module),
        version: "0.1.0",
        symbol: .number,
        description: String(localized: "Change a counter with the dial and reset it with a click.", bundle: .module),
        actions: [
            .init(
                id: actionID,
                name: String(localized: "Counter Value", bundle: .module),
                symbol: .number,
                inputDescriptions: [
                    .init(
                        input: .rotateClockwise,
                        title: String(localized: "Rotate clockwise", bundle: .module),
                        description: String(localized: "Add the configured increment.", bundle: .module)
                    ),
                    .init(
                        input: .rotateCounterclockwise,
                        title: String(localized: "Rotate counterclockwise", bundle: .module),
                        description: String(localized: "Subtract the configured increment.", bundle: .module)
                    ),
                    .init(
                        input: .click,
                        title: String(localized: "Click", bundle: .module),
                        description: String(localized: "Reset the counter to zero.", bundle: .module)
                    )
                ],
                configuration: [
                    .init(
                        id: incrementConfigurationID,
                        name: String(localized: "Increment", bundle: .module),
                        description: String(localized: "Amount added or subtracted per detent.", bundle: .module),
                        kind: .number(defaultValue: 1, range: 1 ... 100, step: 1)
                    )
                ],
                rotationMode: .stepped
            )
        ]
    )
}
