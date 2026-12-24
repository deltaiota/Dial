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

    @Test func commandRequestDoesNotOpenOrEndTheToolSession() async throws {
        let transport = MockAdapterTransport()
        let client = AdapterClient(id: "test.adapter", transport: transport)
        let session = DialAdapterSession(
            targetBundleIdentifier: "com.example.Editor",
            targetProcessIdentifier: 42,
            targetApplicationVersion: "1.0",
            actionID: "command"
        )

        let output = try await client.executeCommand(session)

        #expect(output == nil)
        #expect(client.latestOutput == nil)
        #expect(transport.requests == [
            .metadata(protocolVersion: DialAdapterKit.protocolVersion),
            .executeCommand(session)
        ])
    }

    @Test func rejectedHandshakeShowsTheAdaptersExplanation() async {
        let failure = DialAdapterFailure(code: "protocol-version", message: "Incompatible Dial adapter version.", isRecoverable: false)
        let transport = MockAdapterTransport(metadataResponse: .failure(failure))
        let client = AdapterClient(id: "test.adapter", transport: transport)
        await client.connect()
        #expect(client.state == .failed(failure.message))
        #expect(client.metadata == nil)
        #expect(client.incompatibleProtocol)
        #expect(transport.didInvalidate)
    }

    @Test func explicitInvalidationClearsProtocolIncompatibility() async {
        let failure = DialAdapterFailure(
            code: "protocol-version",
            message: "Incompatible Dial adapter version.",
            isRecoverable: false
        )
        let client = AdapterClient(
            id: "test.adapter",
            transport: MockAdapterTransport(metadataResponse: .failure(failure))
        )

        await client.connect()
        client.invalidate()

        #expect(client.state == .idle)
        #expect(!client.incompatibleProtocol)
    }

    @Test func registryRetryConnectsOnlyTheRequestedAdapterAndPublishesSuccess() async {
        let failure = DialAdapterFailure(
            code: "protocol-version",
            message: "Incompatible Dial adapter version.",
            isRecoverable: false
        )
        let retryTransport = MockAdapterTransport(metadataResponse: .failure(failure))
        let unrelatedTransport = MockAdapterTransport()
        let retryClient = AdapterClient(id: "retry.adapter", transport: retryTransport)
        let unrelatedClient = AdapterClient(id: "unrelated.adapter", transport: unrelatedTransport)
        let registry = AdapterRegistry(adapters: [retryClient, unrelatedClient])
        var updateCount = 0
        registry.didUpdate = { updateCount += 1 }

        await retryClient.connect()
        #expect(retryClient.incompatibleProtocol)
        retryTransport.metadataResponse = .metadata(.init(
            identifier: "retry.adapter",
            name: "Retry Adapter",
            version: "2.0",
            actions: []
        ))
        await registry.retry(retryClient)

        #expect(retryClient.state == .ready)
        #expect(retryClient.metadata?.version == "2.0")
        #expect(!retryClient.incompatibleProtocol)
        #expect(retryTransport.requests.count == 2)
        #expect(unrelatedTransport.requests.isEmpty)
        #expect(updateCount == 1)
    }

    @Test func registryRetryDoesNotPublishAfterItsClientIsRemoved() async {
        let transport = PausingAdapterTransport()
        let client = AdapterClient(id: "test.adapter", transport: transport)
        let registry = AdapterRegistry(adapters: [client])
        var updateCount = 0
        registry.didUpdate = { updateCount += 1 }

        let retry = Task { await registry.retry(client) }
        await transport.waitForFirstMetadataRequest()
        registry.stop()
        transport.releaseFirstMetadata()
        await retry.value

        #expect(registry.adapters.isEmpty)
        #expect(client.state == .idle)
        #expect(updateCount == 0)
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

    @Test func transportInvalidationRequiresAFreshHandshake() async throws {
        let transport = MockAdapterTransport()
        let client = AdapterClient(id: "test.adapter", transport: transport)
        let session = DialAdapterSession(
            targetBundleIdentifier: "com.example.Editor",
            targetProcessIdentifier: 42,
            targetApplicationVersion: "1.0",
            actionID: "timeline"
        )

        await client.connect()
        transport.simulateInvalidation()

        guard case .failed = client.state else {
            Issue.record("Expected invalidation to disconnect the client")
            return
        }
        #expect(client.metadata == nil)

        try await client.begin(session)

        #expect(client.state == .ready)
        #expect(transport.requests == [
            .metadata(protocolVersion: DialAdapterKit.protocolVersion),
            .metadata(protocolVersion: DialAdapterKit.protocolVersion),
            .beginSession(session)
        ])
    }

    @Test func requestOverlappingInvalidationReconnectsAfterTheStaleAttempt() async throws {
        let transport = PausingAdapterTransport()
        let client = AdapterClient(id: "test.adapter", transport: transport)
        let session = DialAdapterSession(
            targetBundleIdentifier: "com.example.Editor",
            targetProcessIdentifier: 42,
            targetApplicationVersion: "1.0",
            actionID: "timeline"
        )

        let staleConnection = Task { await client.connect() }
        await transport.waitForFirstMetadataRequest()
        client.invalidate()
        let release = Task { transport.releaseFirstMetadata() }

        try await client.begin(session)
        await release.value
        await staleConnection.value

        #expect(client.state == .ready)
        #expect(client.metadata?.version == "2.0")
        #expect(transport.connectCount == 2)
        #expect(transport.requests == [
            .metadata(protocolVersion: DialAdapterKit.protocolVersion),
            .metadata(protocolVersion: DialAdapterKit.protocolVersion),
            .beginSession(session)
        ])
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
        guard case let .adapter(configuration) = action.kind else {
            Issue.record("Expected an adapter action")
            return
        }
        #expect(configuration.clickPolicy == .additiveDoubleClick)

        let item = try #require(AdapterSettingsPresentation.items(adapters: [client]).first)
        #expect(item.client === client)
        #expect(item.client?.metadata == metadata)
    }

    @Test func adapterCommandMapsItsDismissalBehavior() async throws {
        let metadata = DialAdapterMetadata(
            identifier: "test.adapter",
            name: "Test Adapter",
            version: "1.0",
            actions: [
                .command(
                    id: "play",
                    name: "Play",
                    symbol: .filmStack,
                    commandDismissal: .keepOpen
                )
            ]
        )
        let client = AdapterClient(
            id: "test.adapter",
            transport: MockAdapterTransport(metadataResponse: .metadata(metadata))
        )
        await client.connect()

        let action = try #require(ActionProviderCatalog.providers(adapters: [client]).last?.actions.first)
        #expect(action.commandDismissal == .keepOpen)
        #expect(action.isCommand)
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
        let items = AdapterSettingsPresentation.items(adapters: [
            .init(id: "beta.second", providerName: "Beta", transport: MockAdapterTransport()),
            .init(id: "alpha.first", providerName: "Alpha", transport: MockAdapterTransport()),
            .init(id: "beta.first", providerName: "Beta", transport: MockAdapterTransport())
        ])

        #expect(items.map(\.id.extensionID) == ["alpha.first", "beta.first", "beta.second"])
    }

    @Test func reconnectingTheSameExtensionReplacesTheDetailsTarget() {
        let old = AdapterClient(id: "editor", transport: MockAdapterTransport())
        let new = AdapterClient(id: "editor", transport: MockAdapterTransport())
        #expect(AdapterListItem(client: old).id != AdapterListItem(client: new).id)
    }
}

@MainActor
private final class MockAdapterTransport: AdapterTransport {
    var requests: [DialAdapterRequest] = []
    var didInvalidate = false
    var metadataResponse: DialAdapterResponse
    private var invalidationHandler: (@MainActor () -> Void)?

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
        case .beginSession, .executeCommand, .endSession:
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

    func setInvalidationHandler(_ handler: (@MainActor () -> Void)?) {
        invalidationHandler = handler
    }

    func simulateInvalidation() {
        invalidationHandler?()
    }
}

@MainActor
private final class PausingAdapterTransport: AdapterTransport {
    private(set) var requests: [DialAdapterRequest] = []
    private(set) var connectCount = 0
    private var metadataRequestCount = 0
    private var firstMetadataContinuation: CheckedContinuation<Void, Never>?
    private var metadataRequestWaiters: [CheckedContinuation<Void, Never>] = []

    func connect() async throws {
        connectCount += 1
    }

    func send(_ request: DialAdapterRequest) async throws -> DialAdapterResponse {
        requests.append(request)
        switch request {
        case .metadata:
            metadataRequestCount += 1
            let waiters = metadataRequestWaiters
            metadataRequestWaiters = []
            waiters.forEach { $0.resume() }
            if metadataRequestCount == 1 {
                await withCheckedContinuation { firstMetadataContinuation = $0 }
            }
            return .metadata(
                .init(
                    identifier: "test.adapter",
                    name: "Test Adapter",
                    version: "\(metadataRequestCount).0",
                    actions: []
                )
            )
        case .beginSession, .executeCommand, .endSession:
            return .acknowledged
        case .handle:
            return .handled(.init())
        case .ping:
            return .pong
        }
    }

    func invalidate() {}

    func waitForFirstMetadataRequest() async {
        guard metadataRequestCount == 0 else { return }
        await withCheckedContinuation { metadataRequestWaiters.append($0) }
    }

    func releaseFirstMetadata() {
        firstMetadataContinuation?.resume()
        firstMetadataContinuation = nil
    }
}
