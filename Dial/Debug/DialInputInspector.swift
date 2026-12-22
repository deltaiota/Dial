#if DEBUG
    import AppKit
    import DialAdapterKit
    import Observation
    import SFSafeSymbols
    import SwiftUI
    import TranslateKit

    @MainActor
    @Observable
    final class DialInputInspectorModel {
        struct RawReportEntry: Identifiable {
            let id: Int
            let buttonState: SurfaceDialReport.ButtonState
            let rotationDelta: Double
            let hidTimestamp: UInt64
            let bytes: String
        }

        enum ActionCategory: Equatable {
            case rotation
            case pressedRotation
            case actionSelection
            case hold
            case menu
            case lifecycle

            var title: LocalizedStringKey {
                switch self {
                case .rotation: "Rotations"
                case .pressedRotation: "Pressed rotations"
                case .actionSelection: "Action selection"
                case .hold: "Press and hold"
                case .menu: "Action menu"
                case .lifecycle: "Lifecycle"
                }
            }
        }

        struct ActionEntry: Identifiable {
            let id: Int
            let title: LocalizedStringKey
            let detail: LocalizedStringKey
            let systemImage: SFSymbol
            let category: ActionCategory
            let rotationDelta: Int?
        }

        struct ActionGroup: Identifiable {
            var id: Int
            let category: ActionCategory
            var entries: [ActionEntry]

            var latest: ActionEntry {
                entries[entries.index(before: entries.endIndex)]
            }

            var netDelta: Int { entries.reduce(0) { $0 + ($1.rotationDelta ?? 0) } }

            var summary: LocalizedStringKey {
                switch category {
                case .rotation, .pressedRotation:
                    "\(entries.count) events · net \(netDelta, format: .number.sign(strategy: .always()))°"
                case .actionSelection, .hold, .menu, .lifecycle:
                    "\(entries.count) events · latest: \(Text(latest.detail))"
                }
            }
        }

        var showsActionHUD = false
        var previewRotation = 0.0
        var previewColor = HUDColorSelection(.init(turns: 0))
        private(set) var rawReports: [RawReportEntry] = []
        private(set) var actions: [ActionEntry] = []
        private(set) var actionGroups: [ActionGroup] = []
        private(set) var expandedActionGroupIDs: Set<Int> = []
        private(set) var physicalButtonIsPressed = false
        private(set) var recognizedPressIsActive = false

        private var nextRawReportID = 0
        private var nextActionID = 0
        private let entryLimit = 5000
        var resetLiveInput: (() -> Void)?
        var selectedSample: DialInputTrace.Sample? = .turn
        var errorMessage: String?
        private(set) var recording = DialInputTrace()
        private(set) var isRecording = false
        private(set) var countdown = 0
        private var replay: DialInputReplay?
        private var recordingStart: UInt64?
        @ObservationIgnored private var playbackTask: Task<Void, Never>?

        var isReplaying: Bool { replay != nil }
        var isBusy: Bool { isRecording || isReplaying }
        var selectedTrace: DialInputTrace { selectedSample?.trace ?? recording }

        func startRecording() {
            guard !isBusy else { return }
            resetLiveInput?()
            clear()
            selectedSample = nil
            recording = .init()
            recordingStart = nil
            isRecording = true
        }

        func receiveLiveReport(_ report: SurfaceDialReport) {
            guard !isReplaying else { return }
            record(report)
            guard isRecording else { return }
            let start = recordingStart ?? report.timestamp
            recordingStart = start
            do {
                try recording.append(report, since: start)
            } catch {
                stop()
                errorMessage = error.localizedDescription
            }
        }

        func load(_ url: URL) {
            guard !isBusy else { return }
            do {
                recording = try .load(url)
                selectedSample = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        func play(runActions: Bool = false, router: ActionRouter = .shared) {
            guard !isBusy else { return }
            let trace = selectedTrace
            do {
                try trace.validate()
            } catch {
                errorMessage = error.localizedDescription
                return
            }
            let recognizer = DialController.makeRecognizer(router: router)
            physicalButtonIsPressed = false
            recognizedPressIsActive = false
            if runActions {
                recognizer.buttonChanged = { [weak router] pressed in
                    router?.buttonChanged(pressed: pressed)
                }
            }
            let player = DialInputReplay(
                recognizer: recognizer,
                onReport: { [weak self] in self?.record($0) },
                onInteraction: { [weak self] interaction in
                    self?.record(interaction)
                    if runActions { router.handle(interaction) }
                }
            )
            replay = player
            resetLiveInput?()
            clear()
            playbackTask = Task { [weak self] in
                guard let self else { return }
                do {
                    if runActions {
                        for seconds in (1 ... 3).reversed() {
                            try Task.checkCancellation()
                            countdown = seconds
                            try await Task.sleep(for: .seconds(1))
                        }
                        countdown = 0
                        router.handle(.cancelled)
                    }
                    try await player.play(trace)
                    if runActions { await router.finishReplay() }
                    try Task.checkCancellation()
                } catch is CancellationError {
                    return
                } catch {
                    errorMessage = error.localizedDescription
                }
                replay = nil
                playbackTask = nil
            }
        }

        func stop() {
            if isRecording {
                isRecording = false
                do {
                    try recording.finishRecording()
                } catch {
                    errorMessage = error.localizedDescription
                }
                if recording.frames.isEmpty { selectedSample = .turn }
            }
            playbackTask?.cancel()
            playbackTask = nil
            replay?.cancel()
            replay = nil
            countdown = 0
            physicalButtonIsPressed = false
            recognizedPressIsActive = false
        }

        func record(_ report: SurfaceDialReport) {
            physicalButtonIsPressed = report.buttonState == .pressed
            if showsActionHUD, report.rotationDelta != 0 {
                previewColor.rotate(degrees: report.rotationDegrees)
                if previewColor.channel == .hue, previewRotation + report.rotationDegrees == 360 {
                    previewRotation = 360
                } else {
                    previewRotation = previewColor.fraction * 360
                }
            }
            nextRawReportID += 1
            rawReports.append(.init(
                id: nextRawReportID,
                buttonState: report.buttonState,
                rotationDelta: report.rotationDegrees,
                hidTimestamp: report.timestamp,
                bytes: report.bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
            ))
            trim(&rawReports)
        }

        func record(_ interaction: DialInteraction) {
            if case let .pressingChanged(isPressed, _) = interaction {
                recognizedPressIsActive = isPressed
            } else if interaction == .cancelled {
                physicalButtonIsPressed = false
                recognizedPressIsActive = false
                if isRecording { stop() }
            }

            nextActionID += 1
            let entry = Self.entry(for: interaction, id: nextActionID)
            actions.append(entry)
            appendToActionGroups(entry)
            trimActions()
        }

        func clear() {
            previewRotation = 0
            previewColor.setFraction(0)
            rawReports.removeAll(keepingCapacity: true)
            actions.removeAll(keepingCapacity: true)
            actionGroups.removeAll(keepingCapacity: true)
            expandedActionGroupIDs.removeAll()
            nextRawReportID = 0
            nextActionID = 0
        }

        private func trim(_ entries: inout [some Any]) {
            guard entries.count > entryLimit else { return }
            entries.removeFirst(entries.count - entryLimit)
        }

        func isActionGroupExpanded(_ id: Int) -> Bool {
            expandedActionGroupIDs.contains(id)
        }

        func toggleActionGroup(_ id: Int) {
            if expandedActionGroupIDs.contains(id) {
                expandedActionGroupIDs.remove(id)
            } else {
                expandedActionGroupIDs.insert(id)
            }
        }

        private func appendToActionGroups(_ entry: ActionEntry) {
            if let lastIndex = actionGroups.indices.last,
               actionGroups[lastIndex].category == entry.category {
                actionGroups[lastIndex].entries.append(entry)
            } else {
                actionGroups.append(.init(id: entry.id, category: entry.category, entries: [entry]))
            }
        }

        private func trimActions() {
            let excess = actions.count - entryLimit
            guard excess > 0 else { return }
            actions.removeFirst(excess)

            var remaining = excess
            while remaining > 0, !actionGroups.isEmpty {
                if actionGroups[0].entries.count <= remaining {
                    remaining -= actionGroups[0].entries.count
                    actionGroups.removeFirst()
                } else {
                    actionGroups[0].entries.removeFirst(remaining)
                    actionGroups[0].id = actionGroups[0].entries[0].id
                    remaining = 0
                }
            }
        }

        private static func entry(for interaction: DialInteraction, id: Int) -> ActionEntry {
            switch interaction {
            case let .rotation(delta, velocity):
                rotationEntry(id: id, delta: delta, velocity: velocity, isPressed: false)
            case let .pressRotation(delta, velocity):
                rotationEntry(id: id, delta: delta, velocity: velocity, isPressed: true)
            case .switchAction:
                simpleEntry(
                    id: id,
                    title: "Switched action",
                    detail: "Short tap released",
                    image: .arrowRightCircle,
                    category: .actionSelection
                )
            case .restoreAction:
                simpleEntry(
                    id: id,
                    title: "Restored action",
                    detail: "Second press began",
                    image: .arrowUturnBackwardCircle,
                    category: .actionSelection
                )
            case .holdArmed:
                simpleEntry(
                    id: id,
                    title: "Hold armed",
                    detail: "Release to run the click action",
                    image: .handTap,
                    category: .hold
                )
            case .click:
                simpleEntry(
                    id: id,
                    title: "Click action",
                    detail: "Armed hold released",
                    image: .cursorarrowClick,
                    category: .hold
                )
            case let .pressingChanged(isPressed, followsClick):
                pressEntry(id: id, isPressed: isPressed, followsClick: followsClick)
            case .menuBegan:
                simpleEntry(
                    id: id,
                    title: "Action menu began",
                    detail: "Second tap released",
                    image: .circleHexagongrid,
                    category: .menu
                )
            case let .menuChanged(delta):
                simpleEntry(
                    id: id,
                    title: "Menu selection",
                    detail: "step \(signed(delta))",
                    image: .dialMedium,
                    category: .menu
                )
            case .menuConfirmPending:
                simpleEntry(
                    id: id,
                    title: "Menu confirmation pending",
                    detail: "Tap released · waiting for another tap",
                    image: .clock,
                    category: .menu
                )
            case .menuCommitted:
                simpleEntry(
                    id: id,
                    title: "Menu selection confirmed",
                    detail: "Selection applied",
                    image: .checkmarkCircle,
                    category: .menu
                )
            case .menuToggleScope:
                simpleEntry(
                    id: id,
                    title: "Menu scope toggled",
                    detail: "Armed hold released",
                    image: .rectangle3Group,
                    category: .menu
                )
            case .menuToggleFavorite:
                simpleEntry(
                    id: id,
                    title: "Quick membership changed",
                    detail: "Second tap released",
                    image: .starCircle,
                    category: .menu
                )
            case let .menuPage(delta):
                simpleEntry(
                    id: id,
                    title: "Menu page changed",
                    detail: "pages \(signed(delta))",
                    image: .rectanglePortraitOnRectanglePortrait,
                    category: .menu
                )
            case .interactionEnded:
                simpleEntry(
                    id: id,
                    title: "Interaction ended",
                    detail: "Action interaction boundary",
                    image: .stopCircle,
                    category: .lifecycle
                )
            case .cancelled:
                simpleEntry(
                    id: id,
                    title: "Cancelled",
                    detail: "Recognizer state reset",
                    image: .xmarkCircle,
                    category: .lifecycle
                )
            }
        }

        private static func rotationEntry(
            id: Int,
            delta: Int,
            velocity: Double,
            isPressed: Bool
        ) -> ActionEntry {
            .init(
                id: id,
                title: isPressed ? "Pressed rotation" : "Rotation",
                detail: "delta \(signed(delta))° · \(speed(velocity))°/s",
                systemImage: isPressed ? .handPointUpLeftAndText : .rotate3d,
                category: isPressed ? .pressedRotation : .rotation,
                rotationDelta: delta
            )
        }

        private static func pressEntry(id: Int, isPressed: Bool, followsClick: Bool) -> ActionEntry {
            simpleEntry(
                id: id,
                title: isPressed ? "Press began" : "Press released",
                detail: followsClick ? "Follows a tap" : "Standalone press",
                image: isPressed ? .buttonProgrammable : .buttonProgrammableSquare,
                category: .hold
            )
        }

        private static func simpleEntry(
            id: Int,
            title: LocalizedStringKey,
            detail: LocalizedStringKey,
            image: SFSymbol,
            category: ActionCategory
        ) -> ActionEntry {
            .init(id: id, title: title, detail: detail, systemImage: image, category: category, rotationDelta: nil)
        }

        private static func signed(_ value: Int) -> String {
            value >= 0 ? "+\(value)" : value.formatted()
        }

        private static func speed(_ value: Double) -> String {
            value.formatted(.number.precision(.fractionLength(0)))
        }
    }

    @MainActor
    final class DialInputInspectorController: NSObject, NSWindowDelegate {
        static let shared = DialInputInspectorController()

        let model = DialInputInspectorModel()
        private var controller: NSWindowController?

        func show() {
            if let controller {
                controller.showWindow(self)
                controller.window?.orderFrontRegardless()
                NSApp.activate()
                return
            }

            model.clear()
            DialController.shared.beginDebugCapture(model)

            let content = DialInputInspectorView(model: model)
            let window = NSWindow(
                contentRect: .init(x: 0, y: 0, width: 980, height: 680),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.contentViewController = NSHostingController(rootView: content)
            window.setContentSize(.init(width: 980, height: 680))
            window.contentMinSize = .init(width: 920, height: 600)
            window.title = #tk("Dial Input Inspector")
            window.delegate = self
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.center()
            controller = NSWindowController(window: window)
            controller?.showWindow(self)
            window.orderFrontRegardless()
            NSApp.activate()
        }

        func close() {
            controller?.close()
        }

        func windowWillClose(_: Notification) {
            DialController.shared.endDebugCapture()
            controller = nil
        }
    }

#endif
