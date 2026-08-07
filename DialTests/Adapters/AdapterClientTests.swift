@testable import Dial
import DialAdapterKit
import Foundation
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
                supportedBundleIdentifiers: ["com.example.Editor"],
                actions: [.init(id: "timeline", name: "Timeline", symbolName: "film.stack")]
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
