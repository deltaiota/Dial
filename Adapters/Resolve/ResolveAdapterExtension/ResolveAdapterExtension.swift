import DialAdapterKit
import ExtensionFoundation
import Foundation

private struct ResolveAdapterConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        let scriptURL = Bundle.main.url(forResource: "resolve_bridge", withExtension: "py")
            ?? URL(filePath: "/missing/resolve_bridge.py")
        connection.exportedInterface = NSXPCInterface(with: DialAdapterXPCProtocol.self)
        connection.exportedObject = ResolveAdapterService(scriptURL: scriptURL)
        connection.resume()
        return true
    }
}

@main
private final class ResolveAdapterExtension: AppExtension {
    var configuration: ResolveAdapterConfiguration {
        ResolveAdapterConfiguration()
    }

    @available(macOS 26.0, *)
    @AppExtensionPoint.Bind
    var boundExtensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "d.iota.Dial", name: "adapter")
    }

    required init() {}
}

private final class ResolveAdapterService: NSObject, DialAdapterXPCProtocol, @unchecked Sendable {
    private let codec = DialAdapterCodec()
    private let handler: ResolveAdapterHandler

    init(scriptURL: URL) {
        self.handler = ResolveAdapterHandler(scriptURL: scriptURL)
    }

    func send(_ requestData: Data, withReply reply: @escaping (Data) -> Void) {
        let replyBox = ReplyBox(reply)
        let codec = codec
        let handler = handler

        Task {
            let response: DialAdapterResponse
            do {
                response = try await handler.handle(codec.decodeRequest(requestData))
            } catch {
                response = .failure(
                    .init(
                        code: "invalid-request",
                        message: error.localizedDescription,
                        isRecoverable: false
                    )
                )
            }
            replyBox.call((try? codec.encode(response)) ?? Data())
        }
    }
}

private final class ReplyBox: @unchecked Sendable {
    private let reply: (Data) -> Void

    init(_ reply: @escaping (Data) -> Void) {
        self.reply = reply
    }

    func call(_ data: Data) {
        reply(data)
    }
}
