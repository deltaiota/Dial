import DialAdapterKit
import Foundation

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

        func foreground() throws -> HUDColor {
            guard let rgba, rgba.count == 4, rgba.allSatisfy({ (0 ... 1).contains($0) }) else { throw Failure.invalidReply }
            return HUDColor(space: .rgb, components: SIMD3(rgba[0], rgba[1], rgba[2]) * 255, alpha: rgba[3])
        }
    }

    enum Failure: LocalizedError {
        case invalidReply, offline, wrongProcess, remote(String)

        var errorDescription: String? {
            switch self {
            case .invalidReply: String(localized: "Invalid reply from Dial Bridge.", bundle: .module)
            case .offline: String(localized: "Enable Dial Bridge in Krita and restart Krita.", bundle: .module)
            case .wrongProcess: String(localized: "Dial Bridge is running in another Krita process.", bundle: .module)
            case let .remote(message): String(localized: String.LocalizationValue(message), bundle: .module)
            }
        }
    }

    public func status() async throws -> (pid: Int32, hasView: Bool) {
        let response = try await send(.init(op: .status))
        guard let hasView = response.hasView else { throw Failure.invalidReply }
        return (response.pid, hasView)
    }

    func send(_ request: Request) async throws -> Response {
        let response: Response
        do {
            response = try await DialLocalBridge.request(request, port: 49382)
        } catch DialLocalBridge.Failure.offline {
            throw Failure.offline
        } catch DialLocalBridge.Failure.invalidReply {
            throw Failure.invalidReply
        }
        guard response.pid > 0, request.pid == nil || response.pid == request.pid else { throw Failure.wrongProcess }
        guard response.ok else { throw Failure.remote(response.error ?? String(localized: "Krita operation failed.", bundle: .module)) }
        return response
    }
}
