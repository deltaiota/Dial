import DialAdapterKit
import ExtensionFoundation
import Foundation

@MainActor
final class XPCAdapterTransport: AdapterTransport {
    private let identity: AppExtensionIdentity
    private let codec = DialAdapterCodec()
    private var process: AppExtensionProcess?
    private var connection: NSXPCConnection?
    private var remote: DialAdapterXPCProtocol?

    init(identity: AppExtensionIdentity) {
        self.identity = identity
    }

    func connect() async throws {
        guard connection == nil else { return }

        let process = try await AppExtensionProcess(
            configuration: .init(appExtensionIdentity: identity)
        )
        let connection = try process.makeXPCConnection()
        connection.remoteObjectInterface = NSXPCInterface(with: DialAdapterXPCProtocol.self)
        connection.resume()

        guard let remote = connection.remoteObjectProxyWithErrorHandler({ _ in }) as? DialAdapterXPCProtocol else {
            connection.invalidate()
            process.invalidate()
            throw AdapterHostError.unavailable
        }

        self.process = process
        self.connection = connection
        self.remote = remote
    }

    func send(_ request: DialAdapterRequest) async throws -> DialAdapterResponse {
        guard let remote else { throw AdapterHostError.unavailable }
        let data = try codec.encode(request)

        return try await withCheckedThrowingContinuation { continuation in
            remote.send(data) { [codec] responseData in
                do {
                    try continuation.resume(returning: codec.decodeResponse(responseData))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func invalidate() {
        remote = nil
        connection?.invalidate()
        connection = nil
        process?.invalidate()
        process = nil
    }
}
