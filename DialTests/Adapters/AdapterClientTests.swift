@testable import Dial
import DialAdapterKit
import Foundation
import SFSafeSymbols
import Testing

@MainActor
struct AdapterClientTests {
    @Test func clientNegotiatesMetadataAndSessionLifecycle() async throws {
        let transport = MockAdapterTransport()
        let client = AdapterClient(id: "test.adapter", transport: transport)

        await client.connect()
        #expect(client.state == .ready)
        #expect(client.metadata?.identifier == "test.adapter")

        try await client.begin(
            .init(
                targetBundleIdentifier: "com.example.Editor",
                targetProcessIdentifier: 42,
                targetApplicationVersion: "1.0",
                actionID: "timeline"
            )
        )
        let output = try await client.handle(.rotation(delta: 1, velocity: 0, isPressed: false, timestamp: 0))
        #expect(output?.displayValue == "1")

        await client.end()
        #expect(transport.requests.last == .endSession)
    }

    @Test func invalidMetadataResponseFailsConnection() async {
        let transport = MockAdapterTransport(metadataResponse: .acknowledged)
        let client = AdapterClient(id: "test.adapter", transport: transport)

        await client.connect()

        guard case .failed = client.state else {
            Issue.record("Expected failed state")
            return
        }
        #expect(transport.didInvalidate)
    }

    @Test func adapterActionAvailabilityDefaultsToGeneralWhenMissing() throws {
        let action = DialAdapterAction(
            id: "general",
            name: "General",
            symbol: .dialMedium,
            inputDescriptions: [.init(input: .rotate, title: "Rotate", description: "Perform the action.")]
        )
        let encoded = try JSONEncoder().encode(action)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "availability")
        object.removeValue(forKey: "clickPolicy")

        let decoded = try JSONDecoder().decode(
            DialAdapterAction.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        #expect(decoded.availability == .general)
        #expect(decoded.clickPolicy == .singleOnly)
    }

    @Test func appSpecificAdapterActionCreatesWhitelistDefault() async throws {
        let metadata = DialAdapterMetadata(
            identifier: "test.adapter",
            name: "Test Adapter",
            version: "1.0",
            symbol: .filmStack,
            description: "Controls the active Resolve timeline.",
            link: URL(string: "https://example.com/resolve-adapter"),
            actions: [
                .init(
                    id: "timeline",
                    name: "Timeline",
                    symbol: .filmStack,
                    inputDescriptions: [
                        .init(input: .rotate, title: "Rotate", description: "Move through the timeline.")
                    ],
                    availability: .applications(["com.example.Editor"]),
                    clickPolicy: .additiveDoubleClick
                )
            ]
        )
        let client = AdapterClient(
            id: "test.adapter",
            providerName: "Resolve Provider",
            transport: MockAdapterTransport(metadataResponse: .metadata(metadata))
        )
        await client.connect()

        let action = try #require(ActionProviderCatalog.providers(adapters: [client]).last?.actions.first)

        #expect(action.defaultApplicationCompatibility == .init(
            mode: .whitelist,
            bundleIdentifiers: ["com.example.Editor"]
        ))
        #expect(action.inputDescriptions == [
            .init(input: .rotate, title: "Rotate", description: "Move through the timeline.")
        ])
        #expect(action.applicationCompatibilityOverride == nil)
        #expect(action.clickPolicy == .additiveDoubleClick)

        let item = try #require(AdapterSettingsPresentation.items(adapters: [client]).first)
        #expect(item.providerName == "Resolve Provider")
        #expect(item.registeredName == "Test Adapter")
        #expect(item.symbol == .filmStack)
        #expect(item.version == "1.0")
        #expect(item.actionCount == 1)
        #expect(item.description == "Controls the active Resolve timeline.")
        #expect(item.link == URL(string: "https://example.com/resolve-adapter"))
    }

    @Test func adapterSettingsSortProviderRows() {
        let items = AdapterSettingsPresentation.sorted(items: [
            .init(
                id: "beta.second",
                providerName: "Beta",
                registeredName: "Second",
                detail: "Ready",
                version: nil,
                actionCount: nil,
                symbol: .puzzlepieceExtensionFill,
                description: nil,
                link: nil
            ),
            .init(
                id: "alpha.first",
                providerName: "Alpha",
                registeredName: "First",
                detail: "Ready",
                version: nil,
                actionCount: nil,
                symbol: .puzzlepieceExtensionFill,
                description: nil,
                link: nil
            ),
            .init(
                id: "beta.first",
                providerName: "Beta",
                registeredName: "First",
                detail: "Ready",
                version: nil,
                actionCount: nil,
                symbol: .puzzlepieceExtensionFill,
                description: nil,
                link: nil
            )
        ])

        #expect(items.map(\.id) == ["alpha.first", "beta.first", "beta.second"])
        #expect(items[1].subtitle == "First · Ready")
    }
}

@MainActor
private final class MockAdapterTransport: AdapterTransport {
    var requests: [DialAdapterRequest] = []
    var didInvalidate = false
    private let metadataResponse: DialAdapterResponse

    init(
        metadataResponse: DialAdapterResponse = .metadata(
            .init(
                identifier: "test.adapter",
                name: "Test Adapter",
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
        )
    ) {
        self.metadataResponse = metadataResponse
    }

    func connect() async throws {}

    func send(_ request: DialAdapterRequest) async throws -> DialAdapterResponse {
        requests.append(request)
        return switch request {
        case .metadata:
            metadataResponse
        case .beginSession, .endSession:
            .acknowledged
        case let .handle(.rotation(delta, _, _, _)):
            .handled(.init(displayValue: delta.formatted()))
        case .handle:
            .handled(.init())
        case .ping:
            .pong
        }
    }

    func invalidate() {
        didInvalidate = true
    }
}
