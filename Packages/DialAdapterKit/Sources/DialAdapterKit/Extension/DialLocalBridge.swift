import Foundation
import Network

/// One newline-delimited JSON exchange over IPv4 loopback. The peer closes after replying.
public enum DialLocalBridge {
    public enum Failure: Error { case offline, invalidReply }

    public static func request<Reply: Decodable>(
        _ request: some Encodable, port: UInt16, timeout: Duration = .milliseconds(900)
    ) async throws -> Reply {
        try Task.checkCancellation()
        guard let port = NWEndpoint.Port(rawValue: port) else { throw Failure.offline }
        var data = try JSONEncoder().encode(request)
        data.append(10)
        let connection = NWConnection(host: .ipv4(.loopback), port: port, using: .tcp)
        let timer = Task {
            try await Task.sleep(for: timeout)
            connection.cancel()
        }
        defer {
            timer.cancel()
            connection.cancel()
        }
        let reply: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                connection.start(queue: .global(qos: .userInitiated))
                connection.send(content: data, completion: .contentProcessed { error in
                    guard error == nil else {
                        continuation.resume(throwing: Failure.offline)
                        return
                    }
                    connection.receive(minimumIncompleteLength: 16384, maximumLength: 16384) { bytes, _, complete, error in
                        guard error == nil, complete, let bytes, bytes.last == 10 else {
                            continuation.resume(throwing: Failure.invalidReply)
                            return
                        }
                        continuation.resume(returning: bytes)
                    }
                })
            }
        } onCancel: {
            connection.cancel()
        }
        try Task.checkCancellation()
        do { return try JSONDecoder().decode(Reply.self, from: reply) }
        catch is DecodingError { throw Failure.invalidReply }
    }
}
