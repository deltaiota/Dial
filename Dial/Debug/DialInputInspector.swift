#if DEBUG
    import AppKit
    import DialAdapterKit
    import Observation
    import SwiftUI

    enum DialInputInspectorTone {
        case rotation
        case click
        case press
        case menu
        case lifecycle
    }

    @MainActor
    @Observable
    final class DialInputInspectorModel {
        struct RawReportEntry: Identifiable {
            let id: Int
            let buttonState: SurfaceDialReport.ButtonState
            let rotationDelta: Int
            let hidTimestamp: UInt64
            let bytes: String
        }

        struct ActionEntry: Identifiable {
            let id: Int
            let title: String
            let detail: String
            let systemImage: String
            let tone: DialInputInspectorTone
        }

        var clickPolicy: DialClickPolicy = .exclusiveDoubleClick
        private(set) var rawReports: [RawReportEntry] = []
        private(set) var actions: [ActionEntry] = []
        private(set) var physicalButtonIsPressed = false
        private(set) var recognizedPressIsActive = false

        private var nextRawReportID = 0
        private var nextActionID = 0
        private let entryLimit = 300

        func record(_ report: SurfaceDialReport) {
            physicalButtonIsPressed = report.buttonState == .pressed
            nextRawReportID += 1
            rawReports.append(.init(
                id: nextRawReportID,
                buttonState: report.buttonState,
                rotationDelta: report.rotationDelta,
                hidTimestamp: report.timestamp,
                bytes: report.bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
            ))
            trim(&rawReports)
        }

        func record(_ gesture: DialGesture) {
            if case let .pressingChanged(isPressed, _) = gesture {
                recognizedPressIsActive = isPressed
            }

            nextActionID += 1
            actions.append(Self.entry(for: gesture, id: nextActionID))
            trim(&actions)
        }

        func clear() {
            rawReports.removeAll(keepingCapacity: true)
            actions.removeAll(keepingCapacity: true)
            nextRawReportID = 0
            nextActionID = 0
        }

        private func trim(_ entries: inout [some Any]) {
            guard entries.count > entryLimit else { return }
            entries.removeFirst(entries.count - entryLimit)
        }

        private static func entry(for gesture: DialGesture, id: Int) -> ActionEntry {
            switch gesture {
            case let .rotation(delta, velocity):
                rotationEntry(id: id, delta: delta, velocity: velocity, isPressed: false)
            case let .pressRotation(delta, velocity):
                rotationEntry(id: id, delta: delta, velocity: velocity, isPressed: true)
            case .click:
                simpleEntry(id: id, title: "Click", detail: "Single click", image: "cursorarrow.click", tone: .click)
            case .doubleClick:
                simpleEntry(
                    id: id,
                    title: "Double click",
                    detail: "Second click completed",
                    image: "cursorarrow.click.2",
                    tone: .click
                )
            case let .pressingChanged(isPressed, followsClick):
                pressEntry(id: id, isPressed: isPressed, followsClick: followsClick)
            case .clickPending:
                simpleEntry(
                    id: id,
                    title: "Click pending",
                    detail: "Awaiting an exclusive double click",
                    image: "clock.badge.questionmark",
                    tone: .click
                )
            case .menuBegan:
                simpleEntry(
                    id: id,
                    title: "Dial menu began",
                    detail: "High-priority hold recognized",
                    image: "circle.hexagongrid",
                    tone: .menu
                )
            case let .menuChanged(delta):
                simpleEntry(
                    id: id,
                    title: "Dial menu selection",
                    detail: "step \(signed(delta))",
                    image: "dial.medium",
                    tone: .menu
                )
            case .menuCommitted:
                simpleEntry(
                    id: id,
                    title: "Dial menu committed",
                    detail: "Button released",
                    image: "checkmark.circle",
                    tone: .menu
                )
            case .interactionEnded:
                simpleEntry(
                    id: id,
                    title: "Interaction ended",
                    detail: "Adapter interaction boundary",
                    image: "stop.circle",
                    tone: .lifecycle
                )
            case .cancelled:
                simpleEntry(
                    id: id,
                    title: "Cancelled",
                    detail: "Recognizer state reset",
                    image: "xmark.circle",
                    tone: .lifecycle
                )
            }
        }

        private static func rotationEntry(
            id: Int,
            delta: Int,
            velocity: Double,
            isPressed: Bool
        ) -> ActionEntry {
            simpleEntry(
                id: id,
                title: isPressed ? "Pressed rotation" : "Rotation",
                detail: "delta \(signed(delta))° · \(speed(velocity))°/s",
                image: isPressed ? "hand.point.up.left.and.text" : "rotate.3d",
                tone: .rotation
            )
        }

        private static func pressEntry(id: Int, isPressed: Bool, followsClick: Bool) -> ActionEntry {
            simpleEntry(
                id: id,
                title: isPressed ? "Press began" : "Press released",
                detail: followsClick ? "Follows a click" : "Standalone press",
                image: isPressed ? "button.programmable" : "button.programmable.square",
                tone: .press
            )
        }

        private static func simpleEntry(
            id: Int,
            title: String,
            detail: String,
            image: String,
            tone: DialInputInspectorTone
        ) -> ActionEntry {
            .init(id: id, title: title, detail: detail, systemImage: image, tone: tone)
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
            DialController.shared.beginDebugCapture(
                reportHandler: { [weak model] report in model?.record(report) },
                gestureHandler: { [weak model] gesture in model?.record(gesture) },
                clickPolicy: { [weak model] in model?.clickPolicy ?? .exclusiveDoubleClick }
            )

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
            window.title = "Dial Input Inspector"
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
