@testable import DialAdapterKit
import Testing

@Test func olderHostsCannotNegotiateSelectorFeedback() async throws {
    let codec = DialAdapterCodec()
    let service = DialAdapterService(handler: SelectorHandler())
    let request = try codec.encode(DialAdapterRequest.metadata(protocolVersion: 6))
    let reply = await withCheckedContinuation { continuation in
        service.send(request) { continuation.resume(returning: $0) }
    }
    guard case let .failure(error) = try codec.decodeResponse(reply) else {
        Issue.record("An older host cannot decode the selector case")
        return
    }
    #expect(error.code == "protocol-version")
    #expect(!error.isRecoverable)
}

private actor SelectorHandler: DialAdapterHandler {
    func handle(_ request: DialAdapterRequest) async -> DialAdapterResponse {
        .metadata(.init(identifier: "com.example.Dial.ToolsAdapter", name: "Tools", version: "1", actions: []))
    }
}
