#if DEBUG
    import AppKit
    import Defaults
    import Luminare
    import SFSafeSymbols
    import SwiftUI
    import TranslateKit

    @MainActor @Observable
    final class SpatialPreviewModel {
        let visibility = DialMenuVisibilityState()
        private(set) var selection: ActionSelection
        private var volume: Float = 0.64
        private var remainder = 0.0
        @ObservationIgnored private lazy var motion = RotationSession<Void> { [weak self] _ in
            self?.visibility.detentFraction = 0
        }

        init(selection: ActionSelection = ActionSelection()) {
            self.selection = selection
            if selection.actions.count < 2 {
                self.selection.load(SystemActionCatalog.defaults, selectedID: SystemActionCatalog.volumeID)
            }
        }

        var expanded: Bool {
            get { visibility.hud == nil }
            set {
                settle()
                visibility.hud = newValue ? nil : .gauge(.volume(level: volume, muted: false))
            }
        }

        func present() async {
            settle()
            visibility.isPresented = false
            // Allow the exit to finish before replaying from the current anchor.
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            visibility.isPresented = true
        }

        func step(_ direction: Int) {
            settle()
            rotate(Double(direction))
        }

        func rotate(_ ticks: Double) {
            guard ticks != 0 else { return }
            let degrees = DialMenuGeometry.stepAngle(actionCount: selection.actions.count)
            let sensitivity = min(max(Defaults[.dialMenuSensitivity], 0.1), 10)
            visibility.flow.rotate(tenths: Int((ticks * degrees * 10 / sensitivity).rounded()))
            if expanded {
                motion.update(pressed: false) {}
                remainder += ticks
                let steps = Int(remainder)
                if steps != 0 {
                    selection.move(steps)
                    remainder -= Double(steps)
                }
                visibility.detentFraction = remainder
            } else {
                volume = min(1, max(0, volume + Float(ticks) * 0.05))
                visibility.hud = .gauge(.volume(level: volume, muted: false))
            }
        }

        private func settle() {
            motion.cancel()
            remainder = 0
            visibility.detentFraction = 0
        }
    }

    struct SpatialPreview: View {
        @Default(.dialMenuStageSize) private var stage
        @Default(.dialMenuThickness) private var thickness
        @Environment(\.accessibilityReduceMotion) private var reduced
        @Environment(\.dismiss) private var dismiss
        @State private var point = CGPoint(x: 18, y: 18)
        @State private var pen = false
        @State private var replay = 0
        @State private var model: SpatialPreviewModel

        init(selection: ActionSelection = ActionSelection()) {
            _model = State(initialValue: SpatialPreviewModel(selection: selection))
        }

        var body: some View {
            VStack(spacing: 12) {
                controls
                GeometryReader { geo in
                    let frame = CGRect(origin: .zero, size: geo.size)
                    let radius = stage / 2 + (model.expanded ? thickness : 0)
                    let input = CGPoint(x: point.x, y: frame.height - point.y)
                    let center = DialMenuPlacement.center(at: input, radius: radius, in: frame, pen: pen)
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(.blue.gradient.opacity(0.15))
                        DialMenuPresentation(
                            selection: model.selection, visibility: model.visibility,
                            snap: .init(center: center, radius: radius, frame: frame)
                        )
                        .position(x: center.x, y: frame.height - center.y)
                        .animation(reduced ? nil : .smooth(duration: 0.24), value: model.expanded)
                        Circle().fill(.primary).frame(width: 6, height: 6).position(point)
                        PreviewInput(point: $point, rotate: model.rotate)
                    }
                    .clipped()
                }
                .help("Drag to position the dial. Scroll to rotate.")
                .task(id: replay) { await model.present() }
            }
            .frame(width: 540, height: 420).padding()
        }

        private var controls: some View {
            @Bindable var model = model
            return HStack(spacing: 12) {
                LuminareToggle("Dial Menu", isOn: $model.expanded).fixedSize()
                LuminareToggle("Stylus", isOn: $pen).fixedSize()
                Spacer()
                LuminareToolbarButtonGroup {
                    Button("Rotate counterclockwise", systemSymbol: .arrowCounterclockwise) { model.step(-1) }
                        .keyboardShortcut(.leftArrow, modifiers: [])
                        .buttonRepeatBehavior(.enabled)
                        .help("Rotate counterclockwise")
                    Button("Replay", systemSymbol: .playFill) { replay += 1 }
                        .keyboardShortcut(.space, modifiers: [])
                        .help("Replay")
                    Button("Rotate clockwise", systemSymbol: .arrowClockwise) { model.step(1) }
                        .keyboardShortcut(.rightArrow, modifiers: [])
                        .buttonRepeatBehavior(.enabled)
                        .help("Rotate clockwise")
                }
                .labelStyle(.iconOnly)
                Button(TK.Action.done) { dismiss() }
                    .buttonStyle(.luminareToolbarText)
                    .fixedSize()
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private struct PreviewInput: NSViewRepresentable {
        @Binding var point: CGPoint
        let rotate: (Double) -> Void

        func makeNSView(context: Context) -> Surface { Surface() }

        func updateNSView(_ view: Surface, context: Context) {
            view.input = self
        }

        final class Surface: NSView {
            var input: PreviewInput?
            override var isFlipped: Bool { true }

            override func mouseDown(with event: NSEvent) {
                let location = convert(event.locationInWindow, from: nil)
                input?.point = CGPoint(
                    x: min(bounds.width, max(0, location.x)),
                    y: min(bounds.height, max(0, location.y))
                )
            }

            override func mouseDragged(with event: NSEvent) { mouseDown(with: event) }

            override func scrollWheel(with event: NSEvent) {
                guard event.momentumPhase.isEmpty else { return }
                let horizontal = event.scrollingDeltaX, vertical = event.scrollingDeltaY
                let delta = abs(horizontal) > abs(vertical) ? horizontal : -vertical
                input?.rotate(event.hasPreciseScrollingDeltas ? delta / 48 : delta)
            }
        }
    }
#endif
