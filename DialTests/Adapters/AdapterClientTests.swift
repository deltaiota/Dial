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
        let output = try await client.handle(.init(kind: .changed, delta: 1))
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
        let action = DialAdapterAction(id: "general", name: "General", symbol: .dialMedium)
        let encoded = try JSONEncoder().encode(action)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "availability")

        let decoded = try JSONDecoder().decode(
            DialAdapterAction.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        #expect(decoded.availability == .general)
    }

    @Test func appSpecificAdapterActionCreatesWhitelistDefault() async throws {
        let metadata = DialAdapterMetadata(
            identifier: "test.adapter",
            name: "Test Adapter",
            version: "1.0",
            actions: [
                .init(
                    id: "timeline",
                    name: "Timeline",
                    symbol: .filmStack,
                    availability: .applications(["com.example.Editor"])
                )
            ]
        )
        let client = AdapterClient(
            id: "test.adapter",
            transport: MockAdapterTransport(metadataResponse: .metadata(metadata))
        )
        await client.connect()

        let action = try #require(ActionProviderCatalog.providers(adapters: [client]).last?.actions.first)

        #expect(action.defaultApplicationCompatibility == .init(
            mode: .whitelist,
            bundleIdentifiers: ["com.example.Editor"]
        ))
        #expect(action.applicationCompatibilityOverride == nil)
    }

    @Test func adapterSettingsGroupProvidersAndSortRows() {
        let groups = AdapterSettingsPresentation.groups(items: [
            .init(id: "beta.second", providerName: "Beta", name: "Second", detail: "Ready"),
            .init(id: "alpha.first", providerName: "Alpha", name: "First", detail: "Ready"),
            .init(id: "beta.first", providerName: "Beta", name: "First", detail: "Ready")
        ])

        #expect(groups.map(\.name) == ["Alpha", "Beta"])
        #expect(groups[1].adapters.map(\.name) == ["First", "Second"])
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
                actions: [.init(id: "timeline", name: "Timeline", symbol: .filmStack)]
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
        case let .handle(event):
            .handled(.init(displayValue: event.delta.formatted()))
        case .ping:
            .pong
        }
    }

    func invalidate() {
        didInvalidate = true
    }
}
