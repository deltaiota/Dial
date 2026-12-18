@testable import DialAdapterKit
import Testing

@Test(arguments: [6, 9]) func olderHostsCannotNegotiateUnsupportedFeedback(version: Int) async throws {
    let codec = DialAdapterCodec()
    let service = DialAdapterService(handler: SelectorHandler())
    let request = try codec.encode(DialAdapterRequest.metadata(protocolVersion: version))
    let reply = await withCheckedContinuation { continuation in
        service.send(request) { continuation.resume(returning: $0) }
    }
    guard case let .failure(error) = try codec.decodeResponse(reply) else {
        Issue.record("The host cannot decode all feedback cases")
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
