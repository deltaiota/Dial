import DialAdapterKit
import Foundation
@testable import ResolveAdapterCore
import Testing

private actor BridgeRecorder {
    private var snapshots: [ResolveBridge.Snapshot]
    private(set) var commands: [ResolveBridge.Command] = []

    init(_ snapshots: [ResolveBridge.Snapshot]) {
        self.snapshots = snapshots
    }

    func send(_ command: ResolveBridge.Command) throws -> ResolveBridge.Snapshot {
        commands.append(command)
        guard !snapshots.isEmpty else { throw TestFailure.missingSnapshot }
        return snapshots.removeFirst()
    }
}

@MainActor
private final class ProcessProbe {
    var acceptsTarget = true
    private(set) var checks: [(String, Int32)] = []

    func check(_ bundleIdentifier: String, _ processIdentifier: Int32) -> Bool {
        checks.append((bundleIdentifier, processIdentifier))
        return acceptsTarget
    }
}

private enum TestFailure: Error {
    case missingSnapshot
}

struct ResolveAdapterHandlerTests {
    private static let bundleIdentifier = "com.blackmagic-design.DaVinciResolve"

    private func target(
        bundleIdentifier: String = Self.bundleIdentifier,
        processIdentifier: Int32 = 42,
        actionID: String = "resolve.timeline",
        framesPerStep: Double? = nil
    ) -> DialAdapterSession {
        let configuration = framesPerStep.map { ["framesPerStep": DialAdapterConfigurationValue.number($0)] } ?? [:]
        return .init(
            targetBundleIdentifier: bundleIdentifier,
            targetProcessIdentifier: processIdentifier,
            targetApplicationVersion: "21.1",
            actionID: actionID,
            configuration: configuration
        )
    }

    private func session(
        bundleIdentifier: String = Self.bundleIdentifier,
        processIdentifier: Int32 = 42,
        actionID: String = "resolve.timeline",
        framesPerStep: Double? = nil
    ) -> DialAdapterRequest {
        .beginSession(
            target(
                bundleIdentifier: bundleIdentifier,
                processIdentifier: processIdentifier,
                actionID: actionID,
                framesPerStep: framesPerStep
            )
        )
    }

    private func snapshot(
        timecode: String = "01:00:10:02",
        progress: Double = 0.5,
        markers: [Double] = [0.1, 0.2],
        fps: String = "23.976",
        markerName: String? = nil,
        moved: Bool
    ) -> ResolveBridge.Snapshot {
        .init(
            timecode: timecode,
            progress: progress,
            markers: markers,
            fps: fps,
            markerName: markerName,
            moved: moved
        )
    }

    @Test func metadataDescribesSteppedTimelineNavigation() {
        let metadata = ResolveAdapterHandler.metadata
        #expect(metadata.identifier == "d.iota.Dial.ResolveAdapter")
        #expect(metadata.name == "Resolve")
        #expect(metadata.applicationCompatibility == .whitelist([Self.bundleIdentifier]))

        guard let action = metadata.actions.first else {
            Issue.record("Missing Resolve timeline action")
            return
        }
        #expect(metadata.actions.count == 2)
        #expect(action.id == "resolve.timeline")
        #expect(action.rotationMode == .stepped)
        #expect(Set(action.inputDescriptions.map(\.input)) == [.rotate, .click, .pressRotateClockwise, .pressRotateCounterclockwise])

        guard let field = action.configuration.first,
              case let .number(defaultValue, range, step) = field.kind
        else {
            Issue.record("Missing frames-per-step configuration")
            return
        }
        #expect(action.configuration.count == 1)
        #expect(field.id == "framesPerStep")
        #expect(defaultValue == 1)
        #expect(range == 1 ... 120)
        #expect(step == 1)

        let command = metadata.actions.first { $0.id == "resolve.timeline.addMarker" }
        #expect(command?.commandDismissal == .dismiss)
        #expect(command?.inputDescriptions.isEmpty == true)
    }

    @Test func addMarkerCommandKeepsTheActiveTimelineSession() async {
        let bridge = BridgeRecorder([
            snapshot(progress: 0.5, markerName: "Dial", moved: true),
            snapshot(progress: 0.6, moved: true)
        ])
        let adapter = ResolveAdapterHandler(
            send: { try await bridge.send($0) },
            processCheck: { _, _ in true }
        )
        #expect(await adapter.handle(session(framesPerStep: 3)) == .acknowledged)

        guard case let .handled(marker) = await adapter.handle(
            .executeCommand(target(actionID: "resolve.timeline.addMarker"))
        ) else {
            Issue.record("Missing add-marker command feedback")
            return
        }
        #expect(marker.displaySubtitle == "Dial")
        #expect(marker.haptic == .detent)

        guard case .handled = await adapter.handle(
            .handle(.rotation(delta: 2, velocity: 0, isPressed: false, timestamp: 1))
        ) else {
            Issue.record("Add-marker command replaced the active timeline session")
            return
        }
        #expect(await bridge.commands == [.addMarker, .move(6)])
    }

    @Test func routesClickFramesAndMarkersWithoutReplaying() async {
        let bridge = BridgeRecorder([
            snapshot(moved: false),
            snapshot(progress: 0.6, moved: true),
            snapshot(progress: 0.8, markerName: "Scene 4", moved: true)
        ])
        let adapter = ResolveAdapterHandler(
            send: { try await bridge.send($0) },
            processCheck: { bundleIdentifier, processIdentifier in
                bundleIdentifier == Self.bundleIdentifier && processIdentifier == 42
            }
        )
        #expect(await adapter.handle(session(framesPerStep: 12)) == .acknowledged)

        guard case let .handled(status) = await adapter.handle(.handle(.click(timestamp: 1))),
              case let .timeline(statusProgress, statusTimecode, statusMarkers)? = status.feedback
        else {
            Issue.record("Missing status feedback")
            return
        }
        #expect(statusProgress == 0.5)
        #expect(statusTimecode == "01:00:10:02")
        #expect(statusMarkers == [0.1, 0.2])
        let frameRate = String(localized: "\("23.976") fps", bundle: .module)
        #expect(status.displaySubtitle == frameRate)
        #expect(status.haptic == .none)

        guard case let .handled(move) = await adapter.handle(
            .handle(.rotation(delta: -3, velocity: 0, isPressed: false, timestamp: 2))
        ) else {
            Issue.record("Missing frame-move feedback")
            return
        }
        #expect(move.haptic == .detent)
        #expect(move.displaySubtitle == frameRate)

        guard case let .handled(marker) = await adapter.handle(
            .handle(.rotation(delta: 2, velocity: 0, isPressed: true, timestamp: 3))
        ) else {
            Issue.record("Missing marker feedback")
            return
        }
        #expect(marker.displaySubtitle == "Scene 4")
        #expect(marker.haptic == .detent)
        #expect(await bridge.commands == [.status, .move(-36), .marker(2)])
    }

    @Test func noActualFrameMoveDoesNotProduceADetent() async {
        let bridge = BridgeRecorder([snapshot(moved: false)])
        let adapter = ResolveAdapterHandler(
            send: { try await bridge.send($0) },
            processCheck: { _, _ in true }
        )
        _ = await adapter.handle(session())

        guard case let .handled(output) = await adapter.handle(
            .handle(.rotation(delta: 1, velocity: 0, isPressed: false, timestamp: 1))
        ) else {
            Issue.record("Missing frame feedback")
            return
        }
        #expect(output.haptic == .none)
        #expect(await bridge.commands == [.move(1)])
    }

    @Test func zeroTurnsAreIgnoredAndOversizedTurnsStayOneWireCommand() async {
        let bridge = BridgeRecorder([snapshot(moved: true)])
        let adapter = ResolveAdapterHandler(
            send: { try await bridge.send($0) },
            processCheck: { _, _ in true }
        )
        _ = await adapter.handle(session(framesPerStep: 120))

        #expect(
            await adapter.handle(
                .handle(.rotation(delta: 0, velocity: 0, isPressed: false, timestamp: 1))
            ) == .acknowledged
        )
        guard case .handled = await adapter.handle(
            .handle(.rotation(delta: .max, velocity: 0, isPressed: false, timestamp: 2))
        ) else {
            Issue.record("Missing bounded move feedback")
            return
        }
        #expect(await bridge.commands == [.move(1_000_000)])
    }

    @Test func processIdentityIsCheckedAtSessionStartAndBeforeEveryCommand() async {
        let probe = await MainActor.run { ProcessProbe() }
        let bridge = BridgeRecorder([snapshot(moved: false)])
        let adapter = ResolveAdapterHandler(
            send: { try await bridge.send($0) },
            processCheck: { probe.check($0, $1) }
        )

        #expect(await adapter.handle(session()) == .acknowledged)
        await MainActor.run { probe.acceptsTarget = false }
        guard case .failure = await adapter.handle(.handle(.click(timestamp: 1))) else {
            Issue.record("Accepted a process that is no longer foreground")
            return
        }
        #expect(await bridge.commands.isEmpty)

        let checks = await MainActor.run { probe.checks }
        #expect(checks.count == 2)
        #expect(checks[0].0 == Self.bundleIdentifier)
        #expect(checks[0].1 == 42)
        #expect(checks[1].0 == Self.bundleIdentifier)
        #expect(checks[1].1 == 42)
    }

    @Test func rejectsWrongBundleProcessActionAndInactiveTarget() async {
        let bridge = BridgeRecorder([])
        let adapter = ResolveAdapterHandler(
            send: { try await bridge.send($0) },
            processCheck: { _, _ in false }
        )
        for request in [
            session(bundleIdentifier: "com.apple.finder"),
            session(processIdentifier: 0),
            session(actionID: "resolve.unknown"),
            session()
        ] {
            guard case .failure = await adapter.handle(request) else {
                Issue.record("Accepted an invalid Resolve target")
                return
            }
        }
        #expect(await bridge.commands.isEmpty)
    }
}
