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

    @Test func rejectedHandshakeShowsTheAdaptersExplanation() async {
        let failure = DialAdapterFailure(code: "protocol-version", message: "Incompatible Dial adapter version.", isRecoverable: false)
        let transport = MockAdapterTransport(metadataResponse: .failure(failure))
        let client = AdapterClient(id: "test.adapter", transport: transport)
        await client.connect()
        #expect(client.state == .failed(failure.message))
        #expect(client.metadata == nil)
        #expect(transport.didInvalidate)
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

    @Test func adapterActionClickPolicyDefaultsWhenMissing() throws {
        let action = DialAdapterAction(
            id: "general",
            name: "General",
            symbol: .dialMedium,
            inputDescriptions: [.init(input: .rotate, title: "Rotate", description: "Perform the action.")]
        )
        let encoded = try JSONEncoder().encode(action)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "clickPolicy")

        let decoded = try JSONDecoder().decode(
            DialAdapterAction.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        #expect(decoded.clickPolicy == .singleOnly)
    }

    @Test func appSpecificAdapterActionCreatesWhitelistDefault() async throws {
        let metadata = DialAdapterMetadata(
            identifier: "test.adapter",
            name: "Test Adapter",
            version: "1.0",
            developer: "Example Studio",
            symbol: .filmStack,
            description: "Controls the active timeline.",
            applicationCompatibility: .whitelist(["com.example.Editor"]),
            link: URL(string: "https://example.com/editor-adapter"),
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
            ]
        )
        let client = AdapterClient(
            id: "test.adapter",
            providerName: "Dial for Editor",
            transport: MockAdapterTransport(metadataResponse: .metadata(metadata))
        )
        await client.connect()

        let action = try #require(ActionProviderCatalog.providers(adapters: [client]).last?.actions.first)
        #expect(ActionProviderCatalog.providers(adapters: [client]).last?.name == "Dial for Editor")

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
        #expect(item.providerName == "Dial for Editor")
        #expect(item.symbol == .filmStack)
        #expect(item.version == "1.0")
        #expect(item.actionCount == 1)
        #expect(client.metadata?.developer == "Example Studio")
        #expect(client.metadata?.description == "Controls the active timeline.")
        #expect(item.link == URL(string: "https://example.com/editor-adapter"))
    }

    @Test func adapterBlacklistCreatesBlacklistDefault() async throws {
        let metadata = DialAdapterMetadata(
            identifier: "test.adapter",
            name: "Test Adapter",
            version: "1.0",
            applicationCompatibility: .blacklist(["com.example.Blocked"]),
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
        let client = AdapterClient(
            id: "test.adapter",
            providerName: "Test Provider",
            transport: MockAdapterTransport(metadataResponse: .metadata(metadata))
        )
        await client.connect()

        let action = try #require(ActionProviderCatalog.providers(adapters: [client]).last?.actions.first)
        #expect(action.defaultApplicationCompatibility == .init(
            mode: .blacklist,
            bundleIdentifiers: ["com.example.Blocked"]
        ))
    }

    @Test func adapterDetailsDistinguishGlobalExcludedAndUnsupportedApps() {
        #expect(AdapterApplicationScope(.blacklist([])) == .all)
        #expect(AdapterApplicationScope(.whitelist([])) == .none)
        #expect(AdapterApplicationScope(.whitelist(["org.example.App"])) == .only(["org.example.App"]))
        #expect(AdapterApplicationScope(.blacklist(["org.example.App"])) == .except(["org.example.App"]))
    }

    @Test func adapterSettingsSortProviderRows() {
        let items = AdapterSettingsPresentation.sorted(items: [
            .init(
                id: "beta.second",
                providerName: "Beta",
                detail: "Ready",
                version: nil,
                actionCount: nil,
                symbol: .puzzlepieceExtensionFill,
                link: nil
            ),
            .init(
                id: "alpha.first",
                providerName: "Alpha",
                detail: "Ready",
                version: nil,
                actionCount: nil,
                symbol: .puzzlepieceExtensionFill,
                link: nil
            ),
            .init(
                id: "beta.first",
                providerName: "Beta",
                detail: "Ready",
                version: nil,
                actionCount: nil,
                symbol: .puzzlepieceExtensionFill,
                link: nil
            )
        ])

        #expect(items.map(\.id) == ["alpha.first", "beta.first", "beta.second"])
        #expect(items[1].detail == "Ready")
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
