import DialAdapterKit
import Foundation
import Network

public struct KritaBridge: Sendable {
    public init() {}

    enum Operation: String, Encodable { case status, color, setColor, adjustTool, stepTool, brushParameter, canvasRotation }

    enum BrushParameter: String, CaseIterable, Encodable, Equatable, Sendable {
        case size, opacity, flow
    }

    struct Request: Encodable, Sendable {
        let version = 1
        let op: Operation
        var pid: Int32?
        var rgba: [Double]?
        var expected: [Double]?
        var parameter: BrushParameter?
        var delta: Int?
        var fine: Bool?
    }

    struct Response: Decodable, Sendable {
        let ok: Bool
        let pid: Int32
        var hasView: Bool?
        var error: String?
        var rgba: [Double]?
        var conditional: Bool?
        var applied: Bool?
        var value: Double?
        var previous: Double?
        var unit: String?

        func foreground() throws -> HubColor {
            guard let rgba, rgba.count == 4, rgba.allSatisfy({ (0 ... 1).contains($0) }) else { throw Failure.invalidReply }
            return HubColor(space: .rgb, components: SIMD3(rgba[0], rgba[1], rgba[2]) * 255, alpha: rgba[3])
        }
    }

    enum Failure: LocalizedError {
        case invalidReply, offline, wrongProcess, remote(String)

        var errorDescription: String? {
            switch self {
            case .invalidReply: String(localized: "Invalid reply from Dial Bridge.")
            case .offline: String(localized: "Enable Dial Bridge in Krita and restart Krita.")
            case .wrongProcess: String(localized: "Dial Bridge is running in another Krita process.")
            case let .remote(message): message
            }
        }
    }

    public func status() async throws -> (pid: Int32, hasView: Bool) {
        let response = try await send(.init(op: .status))
        guard let hasView = response.hasView else { throw Failure.invalidReply }
        return (response.pid, hasView)
    }

    func send(_ request: Request) async throws -> Response {
        var data = try JSONEncoder().encode(request)
        data.append(10)
        let connection = NWConnection(host: .ipv4(.loopback), port: 49382, using: .tcp)
        let timeout = Task {
            try await Task.sleep(for: .milliseconds(900))
            connection.cancel()
        }
        defer {
            timeout.cancel()
            connection.cancel()
        }
        let reply = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                connection.start(queue: .global(qos: .userInitiated))
                connection.send(content: data, completion: .contentProcessed { error in
                    guard error == nil else {
                        continuation.resume(throwing: Failure.offline)
                        return
                    }
                    // The bridge closes after one newline-terminated frame, even on a protocol error.
                    connection.receive(minimumIncompleteLength: 16384, maximumLength: 16384) { data, _, complete, error in
                        guard error == nil, complete, let data, data.last == 10 else {
                            continuation.resume(throwing: Failure.invalidReply)
                            return
                        }
                        continuation.resume(returning: data)
                    }
                })
            }
        } onCancel: {
            connection.cancel()
        }
        try Task.checkCancellation()
        let response = try JSONDecoder().decode(Response.self, from: reply)
        guard response.pid > 0, request.pid == nil || response.pid == request.pid else { throw Failure.wrongProcess }
        guard response.ok else { throw Failure.remote(response.error ?? String(localized: "Krita operation failed.")) }
        return response
    }
}
