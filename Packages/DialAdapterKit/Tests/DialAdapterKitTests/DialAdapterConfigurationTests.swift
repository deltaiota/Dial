@testable import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

struct DialAdapterConfigurationTests {
    @Test func legacyActionConfigurationDefaultsToEmpty() throws {
        let action = makeAction()
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(action)) as? [String: Any]
        )
        object.removeValue(forKey: "configuration")
        object.removeValue(forKey: "rotationMode")

        let decoded = try JSONDecoder().decode(
            DialAdapterAction.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        #expect(decoded.configuration.isEmpty)
        #expect(decoded.rotationMode == .continuous)
    }

    @Test func metadataMergesSharedAndActionFieldsWithoutDuplicateOrInvalidDefinitions() {
        let metadata = makeMetadata(
            sharedConfiguration: [
                .init(id: "enabled", name: "Enabled", kind: .toggle(defaultValue: false)),
                .init(id: "enabled", name: "Duplicate", kind: .text(defaultValue: "ignored")),
                .init(id: "", name: "Missing identifier", kind: .text(defaultValue: "ignored")),
                .init(
                    id: "invalidStep",
                    name: "Invalid step",
                    kind: .number(defaultValue: 1, range: 0 ... 10, step: 0)
                )
            ],
            actionConfiguration: [
                .init(id: "enabled", name: "Action duplicate", kind: .toggle(defaultValue: true)),
                .init(
                    id: "amount",
                    name: "Amount",
                    kind: .number(defaultValue: 2, range: 0 ... 10, step: 2)
                ),
                .init(
                    id: "mode",
                    name: "Mode",
                    kind: .choice(defaultValue: "Normal", options: ["Normal", "Fine"])
                ),
                .init(
                    id: "invalidChoice",
                    name: "Invalid choice",
                    kind: .choice(defaultValue: "Missing", options: ["Normal"])
                )
            ]
        )

        #expect(metadata.configurationFields(for: "timeline").map(\.id) == ["enabled", "amount", "mode"])
        #expect(metadata.configurationFields(for: "missing").isEmpty)
    }

    @Test func translatedChoiceLabelsNeverReplaceStoredValues() throws {
        let field = DialAdapterConfigurationField(
            id: "mode", name: "模式", kind: .choice(defaultValue: "normal", options: ["normal", "fine"]),
            choiceLabels: ["normal": "正常", "fine": "精细"]
        )
        let data = try JSONEncoder().encode(field)
        let decoded = try JSONDecoder().decode(DialAdapterConfigurationField.self, from: data)
        #expect(decoded.label(forChoice: "fine") == "精细")
        let metadata = makeMetadata(sharedConfiguration: [], actionConfiguration: [decoded])
        let values = metadata.configurationValues(for: "timeline", overrides: ["mode": .string("fine")])
        #expect(values["mode"] == .string("fine"))

        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "choiceLabels")
        let old = try JSONDecoder().decode(DialAdapterConfigurationField.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(old.label(forChoice: "fine") == "fine")
    }

    @Test func configurationValuesApplyDefaultsAndNormalizeStoredOverrides() {
        let metadata = makeMetadata(
            sharedConfiguration: [
                .init(id: "enabled", name: "Enabled", kind: .toggle(defaultValue: false)),
                .init(id: "label", name: "Label", kind: .text(defaultValue: "Timeline"))
            ],
            actionConfiguration: [
                .init(
                    id: "amount",
                    name: "Amount",
                    kind: .number(defaultValue: 2, range: 0 ... 10, step: 2)
                ),
                .init(
                    id: "mode",
                    name: "Mode",
                    kind: .choice(defaultValue: "Normal", options: ["Normal", "Fine"])
                )
            ]
        )

        let values = metadata.configurationValues(
            for: "timeline",
            overrides: [
                "enabled": .bool(true),
                "label": .string("Playhead"),
                "amount": .number(9),
                "mode": .string("Unsupported"),
                "unknown": .string("ignored")
            ]
        )

        #expect(values == [
            "enabled": .bool(true),
            "label": .string("Playhead"),
            "amount": .number(10),
            "mode": .string("Normal")
        ])
        #expect(metadata.configurationValues(
            for: "timeline",
            overrides: ["enabled": .string("wrong type"), "amount": .number(.infinity)]
        ) == [
            "enabled": .bool(false),
            "label": .string("Timeline"),
            "amount": .number(2),
            "mode": .string("Normal")
        ])
        #expect(metadata.configurationValues(for: "missing", overrides: values).isEmpty)
    }

    @Test func actionConfigurationRoundTrips() throws {
        let action = makeAction(
            configuration: [
                .init(id: "enabled", name: "Enabled", kind: .toggle(defaultValue: true))
            ],
            rotationMode: .coalesced
        )

        let decoded = try JSONDecoder().decode(
            DialAdapterAction.self,
            from: JSONEncoder().encode(action)
        )

        #expect(decoded == action)
    }

    private func makeMetadata(
        sharedConfiguration: [DialAdapterConfigurationField],
        actionConfiguration: [DialAdapterConfigurationField]
    ) -> DialAdapterMetadata {
        DialAdapterMetadata(
            identifier: "example.adapter",
            name: "Example",
            version: "1.0",
            actions: [makeAction(configuration: actionConfiguration)],
            configuration: sharedConfiguration
        )
    }

    private func makeAction(
        configuration: [DialAdapterConfigurationField] = [],
        rotationMode: DialAdapterRotationMode = .continuous
    ) -> DialAdapterAction {
        DialAdapterAction(
            id: "timeline",
            name: "Timeline",
            symbol: .filmStack,
            inputDescriptions: [
                .init(input: .rotate, title: "Rotate", description: "Move through the timeline.")
            ],
            configuration: configuration,
            rotationMode: rotationMode
        )
    }
}
