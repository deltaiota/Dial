import DialAdapterKit
import Foundation

@MainActor
protocol AdapterTransport: AnyObject {
    func connect() async throws
    func send(_ request: DialAdapterRequest) async throws -> DialAdapterResponse
    func invalidate()
}

enum AdapterHostError: Error, Equatable {
    case unavailable
    case invalidResponse
    case timedOut
    case remote(String)
}
