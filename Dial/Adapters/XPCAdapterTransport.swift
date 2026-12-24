import DialAdapterKit
import ExtensionFoundation
import Foundation

@MainActor
final class XPCAdapterTransport: AdapterTransport {
    private let identities: [AppExtensionIdentity]
    private let codec = DialAdapterCodec()
    private var process: AppExtensionProcess?
    private var connection: NSXPCConnection?
    private var connectionGeneration: UInt = 0
    private var pendingResponses: [UUID: AdapterResponseGate] = [:]
    private var invalidationHandler: (@MainActor () -> Void)?

    init(identities: [AppExtensionIdentity]) {
        self.identities = identities
    }

    func connect() async throws {
        guard connection == nil else { return }

        connectionGeneration &+= 1
        let generation = connectionGeneration
        let process = try await Self.launch(identities) { identity in
            guard generation == self.connectionGeneration else { throw CancellationError() }
            return try await AppExtensionProcess(configuration: .init(appExtensionIdentity: identity))
        }
        guard generation == connectionGeneration else {
            process.invalidate()
            throw AdapterHostError.unavailable
        }

        do {
            let connection = try process.makeXPCConnection()
            connection.remoteObjectInterface = NSXPCInterface(with: DialAdapterXPCProtocol.self)
            connection.interruptionHandler = { [weak self] in
                Task { @MainActor [weak self] in
                    self?.disconnect(generation: generation, notifying: true)
                }
            }
            connection.invalidationHandler = { [weak self] in
                Task { @MainActor [weak self] in
                    self?.disconnect(generation: generation, notifying: true)
                }
            }
            connection.resume()

            self.process = process
            self.connection = connection
        } catch {
            process.invalidate()
            throw error
        }
    }

    /// A moved or trashed container can remain registered alongside its replacement.
    /// Only process launch may try another identity; never repeat an XPC operation.
    static func launch<Identity, Process>(
        _ candidates: [Identity],
        start: @MainActor (Identity) async throws -> Process
    ) async throws -> Process {
        for (index, candidate) in candidates.enumerated() {
            try Task.checkCancellation()
            do {
                return try await start(candidate)
            } catch {
                if error is CancellationError || index == candidates.count - 1 { throw error }
            }
        }
        throw AdapterHostError.unavailable
    }

    func send(_ request: DialAdapterRequest) async throws -> DialAdapterResponse {
        guard let connection else { throw AdapterHostError.unavailable }
        let generation = connectionGeneration
        let data = try codec.encode(request)
        let responseID = UUID()

        return try await withCheckedThrowingContinuation { continuation in
            let gate = AdapterResponseGate(continuation)
            pendingResponses[responseID] = gate
            let timeoutTask = Task { @MainActor [weak self] in
                do {
                    try await Task.sleep(for: .seconds(3))
                } catch {
                    return
                }
                if gate.resume(.failure(AdapterHostError.timedOut)) {
                    self?.finishResponse(responseID)
                    self?.disconnect(generation: generation, notifying: true)
                }
            }
            gate.installTimeoutTask(timeoutTask)

            guard let remote = connection.remoteObjectProxyWithErrorHandler({ [weak self] error in
                guard gate.resume(.failure(error)) else { return }
                Task { @MainActor [weak self] in
                    self?.finishResponse(responseID)
                    self?.disconnect(generation: generation, notifying: true)
                }
            }) as? DialAdapterXPCProtocol else {
                if gate.resume(.failure(AdapterHostError.unavailable)) {
                    Task { @MainActor [weak self] in
                        self?.finishResponse(responseID)
                        self?.disconnect(generation: generation, notifying: true)
                    }
                }
                return
            }

            remote.send(data) { [codec, weak self] responseData in
                let result: Result<DialAdapterResponse, Error> = Result {
                    try codec.decodeResponse(responseData)
                }
                guard gate.resume(result) else { return }
                Task { @MainActor [weak self] in
                    self?.finishResponse(responseID)
                }
            }
        }
    }

    func invalidate() {
        disconnect()
    }

    func setInvalidationHandler(_ handler: (@MainActor () -> Void)?) {
        invalidationHandler = handler
    }

    private func finishResponse(_ id: UUID) {
        pendingResponses.removeValue(forKey: id)
    }

    private func disconnect(generation expectedGeneration: UInt? = nil, notifying: Bool = false) {
        if let expectedGeneration, expectedGeneration != connectionGeneration { return }

        let wasConnected = connection != nil || process != nil
        connectionGeneration &+= 1
        let connection = connection
        self.connection = nil
        connection?.interruptionHandler = nil
        connection?.invalidationHandler = nil
        connection?.invalidate()

        let process = process
        self.process = nil
        process?.invalidate()

        while let (id, gate) = pendingResponses.first {
            pendingResponses.removeValue(forKey: id)
            gate.resume(.failure(AdapterHostError.unavailable))
        }
        if notifying, wasConnected {
            invalidationHandler?()
        }
    }
}

private final class AdapterResponseGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<DialAdapterResponse, Error>?
    private var timeoutTask: Task<Void, Never>?

    init(_ continuation: CheckedContinuation<DialAdapterResponse, Error>) {
        self.continuation = continuation
    }

    func installTimeoutTask(_ task: Task<Void, Never>) {
        let shouldCancel = lock.withLock {
            guard continuation != nil else { return true }
            timeoutTask = task
            return false
        }
        if shouldCancel { task.cancel() }
    }

    @discardableResult
    func resume(_ result: Result<DialAdapterResponse, Error>) -> Bool {
        let pending: (CheckedContinuation<DialAdapterResponse, Error>, Task<Void, Never>?)? = lock.withLock {
            guard let continuation else { return nil }
            self.continuation = nil
            let timeoutTask = timeoutTask
            self.timeoutTask = nil
            return (continuation, timeoutTask)
        }
        pending?.1?.cancel()
        pending?.0.resume(with: result)
        return pending != nil
    }
}
