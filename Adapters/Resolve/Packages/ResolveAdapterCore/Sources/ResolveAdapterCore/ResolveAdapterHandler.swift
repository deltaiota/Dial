import AppKit
import DialAdapterKit
import Foundation
import SFSafeSymbols

public actor ResolveAdapterHandler: DialAdapterHandler {
    typealias ProcessCheck = @MainActor @Sendable (_ bundleIdentifier: String, _ processIdentifier: Int32) -> Bool

    private let send: @Sendable (ResolveBridge.Command) async throws -> ResolveBridge.Snapshot
    private let processCheck: ProcessCheck
    private var session: DialAdapterSession?
    private var framesPerStep = 1

    public init() {
        let bridge = ResolveBridge()
        self.send = { try await bridge.send($0) }
        self.processCheck = Self.defaultProcessCheck
    }

    init(
        send: @escaping @Sendable (ResolveBridge.Command) async throws -> ResolveBridge.Snapshot,
        processCheck: @escaping ProcessCheck
    ) {
        self.send = send
        self.processCheck = processCheck
    }

    public func handle(_ request: DialAdapterRequest) async -> DialAdapterResponse {
        do {
            switch request {
            case .metadata:
                return .metadata(Self.metadata)
            case .ping:
                return .pong
            case .endSession:
                reset()
                return .acknowledged
            case let .beginSession(target):
                reset()
                guard target.targetBundleIdentifier == Self.targetBundleIdentifier,
                      target.targetProcessIdentifier > 0,
                      target.actionID == Self.timelineActionID,
                      await processCheck(target.targetBundleIdentifier, target.targetProcessIdentifier)
                else {
                    throw ResolveAdapterFailure.invalidTarget
                }
                let configuration = Self.metadata.configurationValues(
                    for: target.actionID,
                    overrides: target.configuration
                )
                guard case let .number(configuredFrames) = configuration[Self.framesPerStepConfigurationID] else {
                    throw ResolveAdapterFailure.invalidConfiguration
                }
                framesPerStep = Int(configuredFrames)
                session = target
                return .acknowledged
            case let .executeCommand(command):
                guard command.targetBundleIdentifier == Self.targetBundleIdentifier,
                      command.targetProcessIdentifier > 0,
                      command.actionID == Self.addMarkerActionID,
                      await processCheck(command.targetBundleIdentifier, command.targetProcessIdentifier)
                else {
                    throw ResolveAdapterFailure.invalidTarget
                }
                let snapshot = try await send(.addMarker)
                return .handled(output(for: snapshot))
            case let .handle(event):
                if case .cancelled = event {
                    reset()
                    return .acknowledged
                }
                guard let session else { throw ResolveAdapterFailure.invalidTarget }
                guard let command = command(for: event) else { return .acknowledged }
                guard await processCheck(session.targetBundleIdentifier, session.targetProcessIdentifier) else {
                    reset()
                    throw ResolveAdapterFailure.invalidTarget
                }
                let snapshot = try await send(command)
                return .handled(output(for: snapshot))
            }
        } catch {
            return .failure(
                .init(
                    code: "resolve",
                    message: error.localizedDescription,
                    isRecoverable: true
                )
            )
        }
    }

    private func reset() {
        session = nil
        framesPerStep = 1
    }

    private func command(for event: DialAdapterEvent) -> ResolveBridge.Command? {
        switch event {
        case .click:
            .status
        case let .rotation(delta, _, isPressed, _) where delta != 0:
            if isPressed {
                .marker(clampedWireDelta(delta))
            } else {
                .move(clampedProduct(delta, framesPerStep))
            }
        default:
            nil
        }
    }

    private func output(for snapshot: ResolveBridge.Snapshot) -> DialAdapterOutput {
        let subtitle = if let markerName = snapshot.markerName, !markerName.isEmpty {
            markerName
        } else {
            String(localized: "\(snapshot.fps) fps", bundle: .module)
        }
        return .init(
            displaySubtitle: subtitle,
            haptic: snapshot.moved ? .detent : .none,
            feedback: .timeline(
                progress: snapshot.progress,
                timecode: snapshot.timecode,
                markers: snapshot.markers
            )
        )
    }

    private func clampedProduct(_ lhs: Int, _ rhs: Int) -> Int {
        let (product, overflow) = lhs.multipliedReportingOverflow(by: rhs)
        guard !overflow else { return lhs.signum() * Self.maximumWireDelta }
        return clampedWireDelta(product)
    }

    private func clampedWireDelta(_ delta: Int) -> Int {
        min(Self.maximumWireDelta, max(-Self.maximumWireDelta, delta))
    }

    @MainActor
    private static func defaultProcessCheck(
        bundleIdentifier: String,
        processIdentifier: Int32
    ) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        return app.processIdentifier == processIdentifier && app.bundleIdentifier == bundleIdentifier && !app.isTerminated
    }
}

public extension ResolveAdapterHandler {
    static let metadata = DialAdapterMetadata(
        identifier: "d.iota.Dial.ResolveAdapter",
        name: String(localized: "Resolve", bundle: .module),
        version: "0.1.0",
        developer: "deltaiota",
        symbol: .filmStack,
        description: String(
            localized: "Navigate the DaVinci Resolve timeline by frame or marker.",
            bundle: .module
        ),
        applicationCompatibility: .whitelist([targetBundleIdentifier]),
        actions: [
            .init(
                id: timelineActionID,
                name: String(localized: "Timeline", bundle: .module),
                symbol: .filmStack,
                inputDescriptions: [
                    .init(
                        input: .rotate,
                        title: String(localized: "Rotate", bundle: .module),
                        description: String(
                            localized: "Rotate clockwise to move forward and counterclockwise to move back by the configured number of frames.",
                            bundle: .module
                        )
                    ),
                    .init(
                        input: .click,
                        title: String(localized: "Click", bundle: .module),
                        description: String(
                            localized: "Read the current timeline position.",
                            bundle: .module
                        )
                    ),
                    .init(
                        input: .pressRotateClockwise,
                        title: String(localized: "Press and rotate clockwise", bundle: .module),
                        description: String(localized: "Jump to the next timeline marker.", bundle: .module)
                    ),
                    .init(
                        input: .pressRotateCounterclockwise,
                        title: String(localized: "Press and rotate counterclockwise", bundle: .module),
                        description: String(localized: "Jump to the previous timeline marker.", bundle: .module)
                    )
                ],
                configuration: [
                    .init(
                        id: framesPerStepConfigurationID,
                        name: String(localized: "Frames per step", bundle: .module),
                        description: String(
                            localized: "The number of frames moved for each dial step.",
                            bundle: .module
                        ),
                        kind: .number(defaultValue: 1, range: 1 ... 120, step: 1)
                    )
                ],
                rotationMode: .stepped
            ),
            .command(
                id: addMarkerActionID,
                name: String(localized: "Add Timeline Marker", bundle: .module),
                symbol: .flagFill,
                description: String(localized: "Add a marker at the current timeline position.", bundle: .module)
            )
        ]
    )
}

private extension ResolveAdapterHandler {
    static let targetBundleIdentifier = "com.blackmagic-design.DaVinciResolve"
    static let timelineActionID = "resolve.timeline"
    static let addMarkerActionID = "resolve.timeline.addMarker"
    static let framesPerStepConfigurationID = "framesPerStep"
    static let maximumWireDelta = 1_000_000
}

private enum ResolveAdapterFailure: LocalizedError {
    case invalidConfiguration
    case invalidTarget

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            String(localized: "The Resolve action configuration is invalid.", bundle: .module)
        case .invalidTarget:
            String(localized: "DaVinci Resolve must be running in the foreground.", bundle: .module)
        }
    }
}
