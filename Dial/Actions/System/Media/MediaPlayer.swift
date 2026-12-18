import AppKit
import Defaults

nonisolated enum MediaDestination: String, CaseIterable, Codable, Defaults.Serializable, Defaults.PreferRawRepresentable, Sendable {
    case automatic, music, quickTime, systemKeys

    var player: MediaPlayer? {
        switch self {
        case .automatic, .systemKeys: nil
        case .music: .music
        case .quickTime: .quickTime
        }
    }
}

nonisolated enum MediaPlayer: String, CaseIterable, Sendable {
    case music = "com.apple.Music"
    case quickTime = "com.apple.QuickTimePlayerX"
}

nonisolated struct MediaTarget: Equatable, Sendable {
    let player: MediaPlayer
    let pid: pid_t

    @MainActor static func running() -> [Self] {
        MediaPlayer.allCases.flatMap { player in
            NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue)
                .filter { !$0.isTerminated && $0.isFinishedLaunching }
                .map { Self(player: player, pid: $0.processIdentifier) }
        }
    }

    static func resolve(_ targets: [Self], preferred: MediaPlayer?) throws(MediaNotice) -> Self {
        let candidates = targets.filter { preferred == nil || $0.player == preferred }
        guard let target = candidates.first else { throw .noPlayer }
        guard candidates.count == 1 else { throw .multiplePlayers }
        return target
    }
}

nonisolated struct PlaybackState: Equatable, Sendable {
    let itemID: String
    var position: Double
    let duration: Double
    let isPlaying: Bool
}

nonisolated enum MediaCommand: Equatable, Sendable {
    case toggle, next, previous
}

nonisolated enum MediaAccess: Sendable, Equatable {
    case granted, denied, needsRequest, unavailable
}

nonisolated enum MediaFailure: Error {
    case unavailable, unauthorized, itemChanged, unsupported, timedOut
}

nonisolated enum MediaNotice: Error, Equatable, Sendable {
    case needsAccess, noPlayer, multiplePlayers, unsupported, unavailable
}

protocol MediaTransport: Sendable {
    func access(_ target: MediaTarget, prompt: Bool) async -> MediaAccess
    func snapshot(_ target: MediaTarget) async throws -> PlaybackState
    func seek(_ position: Double, itemID: String, on target: MediaTarget) async throws -> PlaybackState
    func send(_ command: MediaCommand, to target: MediaTarget) async throws
}
