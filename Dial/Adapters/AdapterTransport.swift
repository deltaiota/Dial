import DialAdapterKit
import Foundation
import TranslateKit

@MainActor
protocol AdapterTransport: AnyObject {
    func connect() async throws
    func send(_ request: DialAdapterRequest) async throws -> DialAdapterResponse
    func invalidate()
    func setInvalidationHandler(_ handler: (@MainActor () -> Void)?)
}

extension AdapterTransport {
    func setInvalidationHandler(_: (@MainActor () -> Void)?) {}
}

enum AdapterHostError: Error, Equatable {
    case unavailable
    case invalidResponse
    case timedOut
    case remote(String)
}

extension AdapterHostError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .unavailable: #tk("Adapter unavailable")
        case .invalidResponse: #tk("Invalid adapter response")
        case .timedOut: #tk("Adapter timed out")
        case let .remote(message): message
        }
    }
}
