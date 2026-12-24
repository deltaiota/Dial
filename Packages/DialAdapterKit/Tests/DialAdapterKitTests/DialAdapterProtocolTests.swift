@testable import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

struct DialAdapterProtocolTests {
    private let codec = DialAdapterCodec()

    @Test func metadataRequestRoundTrips() throws {
        let request = DialAdapterRequest.metadata(protocolVersion: DialAdapterKit.protocolVersion)
        #expect(try codec.decodeRequest(codec.encode(request)) == request)
    }

    @Test func typedPressedRotationEventRoundTrips() throws {
        let request = DialAdapterRequest.handle(
            .rotation(delta: -3, velocity: -120, isPressed: true, timestamp: 42)
        )

        #expect(try codec.decodeRequest(codec.encode(request)) == request)
    }

    @Test func commandRequestRoundTripsWithoutASeparatePayloadType() throws {
        let request = DialAdapterRequest.executeCommand(.init(
            targetBundleIdentifier: "com.example.Editor",
            targetProcessIdentifier: 42,
            targetApplicationVersion: "2.0",
            actionID: "timeline.reset",
            configuration: ["confirm": .bool(true)]
        ))

        #expect(try codec.decodeRequest(codec.encode(request)) == request)
    }

    @Test func outputRoundTripsHostAction() throws {
        let response = DialAdapterResponse.handled(
            .init(
                displayValue: "01:00:00:12",
                displaySubtitle: "Timeline",
                haptic: .detent,
                hostAction: .keyChord(keyCode: 0x31, modifiers: 0)
            )
        )

        #expect(try codec.decodeResponse(codec.encode(response)) == response)
    }

    @Test func metadataRetainsConfigurationSchema() throws {
        let metadata = DialAdapterMetadata(
            identifier: "example.adapter",
            name: "Example",
            version: "1.0",
            developer: "Example Studio",
            symbol: .filmStack,
            description: "Controls an editor timeline.",
            applicationCompatibility: .whitelist(["com.example.Editor"]),
            link: URL(string: "https://example.com/adapter"),
            actions: [
                .init(
                    id: "timeline",
                    name: "Timeline",
                    symbol: .filmStack,
                    inputDescriptions: [
                        .init(input: .rotate, title: "Rotate", description: "Move through the timeline.")
                    ],
                    clickPolicy: .additiveDoubleClick
                )
            ],
            configuration: [
                .init(
                    id: "step",
                    name: "Frames per detent",
                    kind: .number(defaultValue: 1, range: 1 ... 30, step: 1)
                )
            ]
        )
        let response = DialAdapterResponse.metadata(metadata)

        #expect(try codec.decodeResponse(codec.encode(response)) == response)
    }

    @Test func adapterCompatibilityDefaultsToAllApplications() throws {
        let metadata = DialAdapterMetadata(
            identifier: "example.adapter",
            name: "Example",
            version: "1.0",
            actions: [
                .init(
                    id: "timeline",
                    name: "Timeline",
                    symbol: .filmStack,
                    inputDescriptions: [
                        .init(input: .rotate, title: "Rotate", description: "Move through the timeline.")
                    ]
                )
            ]
        )
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(metadata)) as? [String: Any]
        )
        object.removeValue(forKey: "applicationCompatibility")
        let decoded = try JSONDecoder().decode(
            DialAdapterMetadata.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        #expect(decoded.applicationCompatibility == .blacklist([]))
        #expect(decoded.developer == nil)
    }

    @Test func commandActionFactorySuppliesCommandDefaults() throws {
        let action = DialAdapterAction.command(
            id: "timeline.reset",
            name: "Reset Timeline",
            symbol: .arrowCounterclockwise,
            description: "Return to the start."
        )

        #expect(action.inputDescriptions.isEmpty)
        #expect(action.commandDismissal == .dismiss)
        #expect(action.rotationMode == .continuous)
        #expect(try JSONDecoder().decode(
            DialAdapterAction.self,
            from: JSONEncoder().encode(action)
        ) == action)
    }

    @Test func toolActionDecodesWithoutCommandMetadata() throws {
        let action = DialAdapterAction(
            id: "timeline",
            name: "Timeline",
            symbol: .filmStack,
            inputDescriptions: [
                .init(input: .rotate, title: "Rotate", description: "Move through the timeline.")
            ]
        )
        let data = try JSONEncoder().encode(action)

        #expect(try JSONDecoder().decode(DialAdapterAction.self, from: data).commandDismissal == nil)
    }

    @Test func adapterActionRejectsMissingInputDescriptions() throws {
        let action = DialAdapterAction(
            id: "timeline",
            name: "Timeline",
            symbol: .filmStack,
            inputDescriptions: [
                .init(input: .rotate, title: "Rotate", description: "Move through the timeline.")
            ]
        )
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(action)) as? [String: Any]
        )
        object.removeValue(forKey: "inputDescriptions")
        let data = try JSONSerialization.data(withJSONObject: object)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DialAdapterAction.self, from: data)
        }
    }
}
