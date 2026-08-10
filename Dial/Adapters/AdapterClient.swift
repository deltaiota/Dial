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

    private let transport: any AdapterTransport

    init(id: String, providerName: String? = nil, transport: any AdapterTransport) {
        self.id = id
        self.providerName = providerName ?? id
        self.transport = transport
    }

    func connect() async {
        guard state == .idle || isFailed else { return }
        state = .connecting

        do {
            try await transport.connect()
            let response = try await transport.send(
                .metadata(protocolVersion: DialAdapterKit.protocolVersion)
            )
            guard case let .metadata(metadata) = response else {
                throw AdapterHostError.invalidResponse
            }
            self.metadata = metadata
            state = .ready
        } catch {
            state = .failed(error.localizedDescription)
            transport.invalidate()
        }
    }

    func begin(_ session: DialAdapterSession) async throws {
        guard state == .ready else { throw AdapterHostError.unavailable }
        let response = try await transport.send(.beginSession(session))
        try acceptAcknowledgement(response)
    }

    func handle(_ event: DialAdapterEvent) async throws -> DialAdapterOutput? {
        guard state == .ready else { throw AdapterHostError.unavailable }
        let response = try await transport.send(.handle(event))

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

    func end() async {
        if state == .ready {
            _ = try? await transport.send(.endSession)
        }
        latestOutput = nil
    }

    func invalidate() {
        transport.invalidate()
        metadata = nil
        latestOutput = nil
        state = .idle
    }

    private var isFailed: Bool {
        if case .failed = state { true } else { false }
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
