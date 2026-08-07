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
            let gate = AdapterResponseGate(continuation)
            Task {
                try? await Task.sleep(for: .seconds(3))
                gate.resume(.failure(AdapterHostError.timedOut))
            }
            remote.send(data) { [codec] responseData in
                do {
                    try gate.resume(.success(codec.decodeResponse(responseData)))
                } catch {
                    gate.resume(.failure(error))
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

private final class AdapterResponseGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<DialAdapterResponse, Error>?

    init(_ continuation: CheckedContinuation<DialAdapterResponse, Error>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<DialAdapterResponse, Error>) {
        let continuation = lock.withLock {
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(with: result)
    }
}
