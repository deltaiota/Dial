import DialAdapterKit
import Foundation

public struct ResolveBridge: Sendable {
    public enum Command: Equatable, Sendable {
        case status, move(Int), marker(Int), addMarker
    }

    public struct Snapshot: Decodable, Sendable {
        public let timecode: String
        public let progress: Double
        public let markers: [Double]
        public let fps: String
        public let markerName: String?
        public let moved: Bool
    }

    private struct Request: Encodable {
        let version = 1
        let op: String
        let delta: Int?

        init(_ command: Command) {
            switch command {
            case .status: (self.op, self.delta) = ("status", nil)
            case let .move(frames): (self.op, self.delta) = ("move", frames)
            case let .marker(count): (self.op, self.delta) = ("marker", count)
            case .addMarker: (self.op, self.delta) = ("addMarker", nil)
            }
        }
    }

    public enum Failure: String, LocalizedError {
        case stopped, offline, noTimeline, unsupportedRate, invalidTimecode, seekFailed, markerFailed, invalidRequest, unavailable

        public var errorDescription: String? {
            switch self {
            case .stopped: String(localized: "Start the bridge in Dial for DaVinci Resolve.", bundle: .module)
            case .offline: String(localized: "Open Resolve Studio and allow local scripting.", bundle: .module)
            case .noTimeline: String(localized: "Open a timeline in Resolve.", bundle: .module)
            case .unsupportedRate: String(localized: "Unsupported timeline frame rate.", bundle: .module)
            case .invalidTimecode: String(localized: "Cannot read this timeline’s timecode.", bundle: .module)
            case .seekFailed: String(localized: "Resolve could not move the playhead.", bundle: .module)
            case .markerFailed: String(localized: "Resolve could not add a timeline marker.", bundle: .module)
            case .invalidRequest: String(localized: "Incompatible Resolve bridge.", bundle: .module)
            case .unavailable: String(localized: "Resolve did not return a valid timeline position.", bundle: .module)
            }
        }
    }

    private struct Reply: Decodable {
        enum CodingKeys: CodingKey { case ok, error }
        let snapshot: Snapshot

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            guard try fields.decode(Bool.self, forKey: .ok) else {
                let code = try fields.decode(String.self, forKey: .error)
                throw Failure(rawValue: code) ?? Failure.unavailable
            }
            self.snapshot = try Snapshot(from: decoder)
            guard !snapshot.timecode.isEmpty, !snapshot.fps.isEmpty, (0 ... 1).contains(snapshot.progress),
                  snapshot.markers.count <= 96, snapshot.markers.allSatisfy({ (0 ... 1).contains($0) }) else {
                throw Failure.unavailable
            }
        }
    }

    public init() {}

    public func send(_ command: Command) async throws -> Snapshot {
        do {
            let reply: Reply = try await DialLocalBridge.request(Request(command), port: 49383, timeout: .milliseconds(1600))
            return reply.snapshot
        } catch DialLocalBridge.Failure.offline {
            throw Failure.stopped
        } catch DialLocalBridge.Failure.invalidReply {
            throw Failure.unavailable
        }
    }
}
