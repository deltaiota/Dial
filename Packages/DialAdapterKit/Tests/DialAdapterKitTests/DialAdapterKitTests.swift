@testable import DialAdapterKit
import Testing

@Test(arguments: [6, 9, 10, 12]) func incompatibleProtocolsFailBeforeReachingTheHandler(version: Int) async throws {
    let codec = DialAdapterCodec()
    let service = DialAdapterService(handler: SelectorHandler())
    let request = try codec.encode(DialAdapterRequest.metadata(protocolVersion: version))
    let reply = await withCheckedContinuation { continuation in
        service.send(request) { continuation.resume(returning: $0) }
    }
    guard case let .failure(error) = try codec.decodeResponse(reply) else {
        Issue.record("The incompatible protocol version was accepted")
        return
    }
    #expect(error.code == "protocol-version")
    #expect(!error.isRecoverable)
}

@Test func currentProtocolReachesTheHandler() async throws {
    let codec = DialAdapterCodec()
    let service = DialAdapterService(handler: SelectorHandler())
    let request = try codec.encode(DialAdapterRequest.metadata(protocolVersion: DialAdapterKit.protocolVersion))
    let reply = await withCheckedContinuation { continuation in
        service.send(request) { continuation.resume(returning: $0) }
    }

    guard case .metadata = try codec.decodeResponse(reply) else {
        Issue.record("The current protocol version was rejected")
        return
    }
}

private actor SelectorHandler: DialAdapterHandler {
    func handle(_ request: DialAdapterRequest) async -> DialAdapterResponse {
        .metadata(.init(identifier: "com.example.Dial.ToolsAdapter", name: "Tools", version: "1", actions: []))
    }
}
