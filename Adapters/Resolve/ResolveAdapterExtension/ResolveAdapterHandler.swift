import DialAdapterKit
import Foundation
import ResolveAdapterCore
import SFSafeSymbols

actor ResolveAdapterHandler {
    private let bridge: ResolveBridge
    private var session: DialAdapterSession?
    private var timelineState: ResolveTimelineState?
    private var currentFrame: Int?

    init(scriptURL: URL) {
        self.bridge = ResolveBridge(scriptURL: scriptURL)
    }

    func handle(_ request: DialAdapterRequest) async -> DialAdapterResponse {
        do {
            switch request {
            case .metadata:
                return .metadata(Self.metadata)
            case let .beginSession(session):
                try await begin(session)
                return .acknowledged
            case let .handle(event):
                return try await .handled(handleEvent(event))
            case .endSession:
                session = nil
                timelineState = nil
                currentFrame = nil
                return .acknowledged
            case .ping:
                return .pong
            }
        } catch {
            return .failure(
                .init(
                    code: "resolve-error",
                    message: error.localizedDescription,
                    isRecoverable: true
                )
            )
        }
    }

    private func begin(_ session: DialAdapterSession) async throws {
        let state = try await bridge.timelineState()
        guard Self.supportedPages.contains(state.page) else {
            throw DialAdapterFailure(
                code: "unsupported-page",
                message: "Timeline control is unavailable on Resolve's \(state.page) page.",
                isRecoverable: true
            )
        }
        guard Self.metadata.actions.contains(where: { $0.id == session.actionID }) else {
            throw DialAdapterFailure(
                code: "unknown-action",
                message: "The requested Resolve action is unavailable.",
                isRecoverable: false
            )
        }

        self.session = session
        timelineState = state
        currentFrame = ResolveTimecode(state.timecode)?.frameNumber(frameRate: state.frameRate)
    }

    private func handleEvent(_ event: DialAdapterEvent) async throws -> DialAdapterOutput {
        guard let session else {
            throw DialAdapterFailure(
                code: "no-session",
                message: "The Resolve adapter session has not started.",
                isRecoverable: true
            )
        }

        if case .click = event {
            return .init(hostAction: .keyChord(keyCode: 0x31, modifiers: 0))
        }

        switch session.actionID {
        case "timeline.frames":
            return try await stepTimeline(event, unit: framesPerDetent(in: session))
        case "timeline.seconds":
            guard let timelineState else { throw DialAdapterFailure.missingTimeline }
            let step = max(1, Int(timelineState.frameRate.rounded())) * secondsPerDetent(in: session)
            return try await stepTimeline(event, unit: step)
        case "timeline.edits":
            guard case let .rotation(delta, _, _, _) = event, delta != 0 else { return .init() }
            return .init(
                haptic: .detent,
                hostAction: .keyChord(keyCode: delta > 0 ? 0x7D : 0x7E, modifiers: 0)
            )
        case "playback.shuttle":
            return shuttle(event)
        default:
            throw DialAdapterFailure(
                code: "unknown-action",
                message: "The requested Resolve action is unavailable.",
                isRecoverable: false
            )
        }
    }

    private func stepTimeline(_ event: DialAdapterEvent, unit: Int) async throws -> DialAdapterOutput {
        guard case let .rotation(delta, _, _, _) = event, delta != 0 else { return .init() }
        guard let timelineState,
              let frameRange = timelineState.frameRange,
              let currentFrame
        else {
            throw DialAdapterFailure.missingTimeline
        }

        let targetFrame = min(max(currentFrame + delta * unit, frameRange.lowerBound), frameRange.upperBound)
        let sourceTimecode = ResolveTimecode(timelineState.timecode)
        let target = ResolveTimecode(
            frameNumber: targetFrame,
            frameRate: timelineState.frameRate,
            dropFrame: sourceTimecode?.isDropFrame == true
        )
        let result = try await bridge.setTimecode(target.stringValue)
        self.currentFrame = ResolveTimecode(result.timecode)?.frameNumber(frameRate: timelineState.frameRate) ?? targetFrame

        return .init(
            displayValue: result.timecode,
            displaySubtitle: "DaVinci Resolve",
            haptic: .detent
        )
    }

    private func shuttle(_ event: DialAdapterEvent) -> DialAdapterOutput {
        switch event {
        case let .rotation(delta, _, _, _) where delta > 0:
            .init(hostAction: .keyChord(keyCode: 0x25, modifiers: 0))
        case let .rotation(delta, _, _, _) where delta < 0:
            .init(hostAction: .keyChord(keyCode: 0x26, modifiers: 0))
        case .interactionEnded, .cancelled, .pressingChanged(isPressed: false, followsClick: _, timestamp: _):
            .init(hostAction: .keyChord(keyCode: 0x28, modifiers: 0))
        default:
            .init()
        }
    }

    private func framesPerDetent(in session: DialAdapterSession) -> Int {
        guard case let .number(value) = session.configuration["framesPerDetent"] else { return 1 }
        return max(1, Int(value.rounded()))
    }

    private func secondsPerDetent(in session: DialAdapterSession) -> Int {
        guard case let .number(value) = session.configuration["secondsPerDetent"] else { return 1 }
        return max(1, Int(value.rounded()))
    }

    private static let supportedPages = ["cut", "edit", "color", "fairlight", "deliver"]
    private static let localizationBundle = Bundle(for: ResolveAdapterLocalizationToken.self)

    private static func localized(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: localizationBundle)
    }

    private static let metadata = DialAdapterMetadata(
        identifier: "d.iota.Dial.ResolveAdapter",
        name: localized("DaVinci Resolve"),
        version: "0.1.0",
        symbol: .filmStack,
        description: localized("Navigate DaVinci Resolve timelines by frame, time, edit point, or shuttle speed."),
        actions: [
            .init(
                id: "timeline.frames",
                name: localized("Timeline Frames"),
                symbol: SFSymbol(rawValue: "film.stack"),
                inputDescriptions: [
                    .init(
                        id: "rotate",
                        title: localized("Rotate"),
                        description: localized("Move the playhead by the configured number of frames.")
                    ),
                    .init(id: "click", title: localized("Click"), description: localized("Toggle playback."))
                ],
                availability: .applications(["com.blackmagic-design.DaVinciResolve"])
            ),
            .init(
                id: "timeline.seconds",
                name: localized("Timeline Seconds"),
                symbol: SFSymbol(rawValue: "goforward.10"),
                inputDescriptions: [
                    .init(
                        id: "rotate",
                        title: localized("Rotate"),
                        description: localized("Move the playhead by the configured number of seconds.")
                    ),
                    .init(id: "click", title: localized("Click"), description: localized("Toggle playback."))
                ],
                availability: .applications(["com.blackmagic-design.DaVinciResolve"])
            ),
            .init(
                id: "timeline.edits",
                name: localized("Edit Points"),
                symbol: SFSymbol(rawValue: "timeline.selection"),
                inputDescriptions: [
                    .init(
                        id: "rotate-clockwise",
                        title: localized("Rotate clockwise"),
                        description: localized("Move to the next edit point.")
                    ),
                    .init(
                        id: "rotate-counterclockwise",
                        title: localized("Rotate counterclockwise"),
                        description: localized("Move to the previous edit point.")
                    ),
                    .init(id: "click", title: localized("Click"), description: localized("Toggle playback."))
                ],
                availability: .applications(["com.blackmagic-design.DaVinciResolve"])
            ),
            .init(
                id: "playback.shuttle",
                name: localized("Shuttle"),
                symbol: SFSymbol(rawValue: "forward.end.alt.fill"),
                inputDescriptions: [
                    .init(
                        id: "rotate-clockwise",
                        title: localized("Rotate clockwise"),
                        description: localized("Shuttle playback forward.")
                    ),
                    .init(
                        id: "rotate-counterclockwise",
                        title: localized("Rotate counterclockwise"),
                        description: localized("Shuttle playback backward.")
                    ),
                    .init(id: "click", title: localized("Click"), description: localized("Toggle playback."))
                ],
                availability: .applications(["com.blackmagic-design.DaVinciResolve"])
            )
        ],
        configuration: [
            .init(
                id: "framesPerDetent",
                name: "Frames per detent",
                kind: .number(defaultValue: 1, range: 1 ... 30, step: 1)
            ),
            .init(
                id: "secondsPerDetent",
                name: "Seconds per detent",
                kind: .number(defaultValue: 1, range: 1 ... 10, step: 1)
            )
        ]
    )
}

private extension DialAdapterFailure {
    static let missingTimeline = DialAdapterFailure(
        code: "missing-timeline",
        message: "No Resolve timeline is available.",
        isRecoverable: true
    )
}

private final class ResolveAdapterLocalizationToken {}
