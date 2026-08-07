import Foundation

public struct DialAdapterCodec: Sendable {
    private let encoder = PropertyListEncoder()
    private let decoder = PropertyListDecoder()

    public init() {
        encoder.outputFormat = .binary
    }

    public func encode(_ request: DialAdapterRequest) throws -> Data {
        try encoder.encode(request)
    }

    public func encode(_ response: DialAdapterResponse) throws -> Data {
        try encoder.encode(response)
    }

    public func decodeRequest(_ data: Data) throws -> DialAdapterRequest {
        try decoder.decode(DialAdapterRequest.self, from: data)
    }

    public func decodeResponse(_ data: Data) throws -> DialAdapterResponse {
        try decoder.decode(DialAdapterResponse.self, from: data)
    }
}
