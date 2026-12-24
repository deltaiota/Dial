import DialAdapterKit
import Foundation
import Observation

@MainActor
@Observable
final class AdapterClient: Identifiable {
    enum State: Equatable {
        case idle
        case connecting
        case ready
        case failed(String)
    }

    let id: String
    let providerName: String
    private(set) var state: State = .idle
    private(set) var metadata: DialAdapterMetadata?
    private(set) var latestOutput: DialAdapterOutput?
    private(set) var incompatibleProtocol = false

    private let transport: any AdapterTransport
    private var lifecycleGeneration: UInt = 0
    private var connectionAttemptGeneration: UInt?
    private var connectionWaiters: [CheckedContinuation<Void, Never>] = []

    init(id: String, providerName: String? = nil, transport: any AdapterTransport) {
        self.id = id
        self.providerName = providerName ?? id
        self.transport = transport
        transport.setInvalidationHandler { [weak self] in
            self?.transportDidInvalidate()
        }
    }

    func connect() async {
        let requestedGeneration = lifecycleGeneration
        while connectionAttemptGeneration != nil {
            await withCheckedContinuation { connectionWaiters.append($0) }
            guard requestedGeneration == lifecycleGeneration else { return }
        }
        guard state == .idle || isFailed else { return }

        let generation = lifecycleGeneration
        connectionAttemptGeneration = generation
        incompatibleProtocol = false
        state = .connecting
        defer { finishConnectionAttempt(generation: generation) }

        do {
            try await transport.connect()
            guard generation == lifecycleGeneration else { return }
            let response = try await transport.send(
                .metadata(protocolVersion: DialAdapterKit.protocolVersion)
            )
            guard generation == lifecycleGeneration else { return }
            switch response {
            case let .metadata(metadata):
                self.metadata = metadata
                state = .ready
            case let .failure(failure):
                incompatibleProtocol = failure.code == "protocol-version"
                throw AdapterHostError.remote(failure.message)
            default:
                throw AdapterHostError.invalidResponse
            }
        } catch {
            guard generation == lifecycleGeneration else { return }
            failConnection(with: error)
        }
    }

    func begin(_ session: DialAdapterSession) async throws {
        if state != .ready { await connect() }
        guard state == .ready else { throw AdapterHostError.unavailable }
        let response = try await send(.beginSession(session))
        try acceptAcknowledgement(response)
    }

    func handle(_ event: DialAdapterEvent) async throws -> DialAdapterOutput? {
        guard state == .ready else { throw AdapterHostError.unavailable }
        let response = try await send(.handle(event))

        switch response {
        case let .handled(output):
            latestOutput = output
            return output
        case .acknowledged:
            return nil
        case let .failure(failure):
            throw AdapterHostError.remote(failure.message)
        default:
            throw AdapterHostError.invalidResponse
        }
    }

    /// Commands use the adapter connection without opening, replacing, or ending its active tool session.
    func executeCommand(_ session: DialAdapterSession) async throws -> DialAdapterOutput? {
        if state != .ready { await connect() }
        guard state == .ready else { throw AdapterHostError.unavailable }

        let response = try await send(.executeCommand(session))
        switch response {
        case let .handled(output):
            return output
        case .acknowledged:
            return nil
        case let .failure(failure):
            throw AdapterHostError.remote(failure.message)
        default:
            throw AdapterHostError.invalidResponse
        }
    }

    func end() async {
        if state == .ready {
            _ = try? await send(.endSession)
        }
        latestOutput = nil
    }

    func invalidate() {
        lifecycleGeneration &+= 1
        transport.invalidate()
        metadata = nil
        latestOutput = nil
        incompatibleProtocol = false
        state = .idle
    }

    private var isFailed: Bool {
        if case .failed = state { true } else { false }
    }

    private func send(_ request: DialAdapterRequest) async throws -> DialAdapterResponse {
        let generation = lifecycleGeneration
        do {
            let response = try await transport.send(request)
            guard generation == lifecycleGeneration, state == .ready else {
                throw AdapterHostError.unavailable
            }
            return response
        } catch {
            if generation == lifecycleGeneration { failConnection(with: error) }
            throw error
        }
    }

    private func failConnection(with error: Error) {
        lifecycleGeneration &+= 1
        transport.invalidate()
        metadata = nil
        latestOutput = nil
        state = .failed(error.localizedDescription)
    }

    private func transportDidInvalidate() {
        guard state == .connecting || state == .ready else { return }
        lifecycleGeneration &+= 1
        metadata = nil
        latestOutput = nil
        state = .failed(AdapterHostError.unavailable.localizedDescription)
    }

    private func finishConnectionAttempt(generation: UInt) {
        if connectionAttemptGeneration == generation {
            connectionAttemptGeneration = nil
        }
        let waiters = connectionWaiters
        connectionWaiters = []
        waiters.forEach { $0.resume() }
    }

    private func acceptAcknowledgement(_ response: DialAdapterResponse) throws {
        switch response {
        case .acknowledged:
            break
        case let .failure(failure):
            throw AdapterHostError.remote(failure.message)
        default:
            throw AdapterHostError.invalidResponse
        }
    }
}
