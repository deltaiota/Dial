import Foundation

public protocol DialAdapterHandler: Actor {
    func handle(_ request: DialAdapterRequest) async -> DialAdapterResponse
}

public final class DialAdapterService: NSObject, DialAdapterXPCProtocol, Sendable {
    private let handler: any DialAdapterHandler

    public init(handler: any DialAdapterHandler) {
        self.handler = handler
    }

    public static func accept(_ connection: NSXPCConnection, handler: any DialAdapterHandler) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: DialAdapterXPCProtocol.self)
        connection.exportedObject = DialAdapterService(handler: handler)
        connection.resume()
        return true
    }

    public func send(_ data: Data, withReply reply: @escaping (Data) -> Void) {
        let reply = Reply(call: reply)
        Task { [handler] in
            let codec = DialAdapterCodec()
            let response: DialAdapterResponse
            do {
                let request = try codec.decodeRequest(data)
                if case let .metadata(version) = request, version != DialAdapterKit.protocolVersion {
                    response = .failure(.init(
                        code: "protocol-version",
                        message: String(localized: "Incompatible Dial adapter version.", bundle: .module),
                        isRecoverable: false
                    ))
                } else {
                    response = await handler.handle(request)
                }
            } catch {
                response = .failure(.init(code: "invalid-request", message: error.localizedDescription, isRecoverable: false))
            }
            reply.call((try? codec.encode(response)) ?? Data())
        }
    }

    /// NSXPC reply blocks are safe to call once from any queue.
    private struct Reply: @unchecked Sendable {
        let call: (Data) -> Void
    }
}
