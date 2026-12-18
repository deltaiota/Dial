import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SimulatorPanel: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = SimulatorModel()
    private var panel: NSPanel?

    static func runApplication() {
        let application = NSApplication.shared
        let delegate = SimulatorPanel()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_: Notification) {
        let window = NSPanel(
            contentRect: .zero,
            styleMask: [.titled, .closable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.title = String(localized: "Dial Simulator")
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        let view = NSHostingView(rootView: Controls(model: model))
        window.contentView = view
        window.setContentSize(view.fittingSize)
        if let screen = NSScreen.main {
            window.setFrameTopLeftPoint(.init(
                x: screen.visibleFrame.maxX - window.frame.width - 32,
                y: screen.visibleFrame.maxY - 40
            ))
        }
        window.setFrameAutosaveName("Simulator")
        panel = window
        window.orderFrontRegardless()
        model.connect()
    }

    func windowWillClose(_: Notification) {
        model.disconnect()
        NSApp.terminate(nil)
    }
}

private struct Controls: View {
    @Bindable var model: SimulatorModel

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 7) {
                Circle().fill(model.connected ? Color.green : .secondary).frame(width: 8, height: 8)
                if model.connected { Text("Connected") } else if model.connecting {
                    Text("Connecting…")
                } else { Text("Disconnected") }
                Spacer()
                if model.connected {
                    Button("Disconnect") { model.disconnect() }
                } else {
                    Button("Connect") { model.connect() }.disabled(model.connecting)
                }
            }
            ZStack {
                DialFace(model: model)
                DialInteraction(model: model)
                    .accessibilityHidden(true)
            }
            .frame(width: 254, height: 254)
            .opacity(model.connected ? 1 : 0.64)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Dial")
            .accessibilityValue("\(model.angle, format: .number.precision(.fractionLength(0 ... 1))) degrees")
            .accessibilityAdjustableAction { direction in model.turn(direction == .increment ? 1 : -1) }
            .accessibilityAction { model.press(true); model.press(false) }
            Group {
                if let error = model.error {
                    Text(verbatim: error).foregroundStyle(.red)
                } else {
                    Text("Drag the rim to turn. Press the center and drag sideways to turn while pressing.")
                }
            }
            .multilineTextAlignment(.center)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(height: 46)
            HStack {
                Text("Haptics")
                Spacer()
                if model.continuous {
                    Text("Continuous").foregroundStyle(.tint)
                } else if model.pulsing {
                    Text("Pulse").foregroundStyle(.tint)
                } else {
                    Text("Idle").foregroundStyle(.secondary)
                }
                Divider().frame(height: 13)
                Text("\(model.pulses) pulses").monospacedDigit()
            }
            Divider()
            HStack {
                Picker("Recording", selection: $model.sample) {
                    ForEach(DialInputTrace.Sample.allCases, id: \.self) { sample in
                        Text(sample.title).tag(Optional(sample))
                    }
                    if model.recording != nil {
                        Divider()
                        Text(verbatim: model.filename).tag(nil as DialInputTrace.Sample?)
                    }
                }
                .labelsHidden()
                .disabled(model.playback != nil)
                Button("Open…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    if panel.runModal() == .OK, let url = panel.url { model.load(url) }
                }
                .disabled(model.playback != nil)
                if model.playback != nil {
                    Button("Stop") { model.stop() }
                } else {
                    Button("Play") { model.play() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canTurn || model.pressed)
                }
            }
        }
        .frame(width: 292)
        .padding(18)
        .background(.regularMaterial)
    }
}

private struct DialFace: View {
    let model: SimulatorModel

    var body: some View {
        ZStack {
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                for tick in 0 ..< 72 {
                    let major = tick.isMultiple(of: 6)
                    let rect = CGRect(x: -0.8, y: -126, width: 1.6, height: major ? 9 : 4)
                    let tickPath = Path(roundedRect: rect, cornerRadius: 1)
                    context.fill(tickPath, with: .color(.primary.opacity(major ? 0.55 : 0.22)))
                    context.rotate(by: .degrees(5))
                }
            }
            Circle()
                .fill(.linearGradient(colors: [.white, .init(white: 0.62)], startPoint: .top, endPoint: .bottom))
                .frame(width: 218, height: 218)
                .shadow(color: .black.opacity(0.24), radius: 7, y: 6)
                .overlay {
                    Circle().strokeBorder(.tint, lineWidth: model.pulsing || model.continuous ? 4 : 0)
                }
            Circle()
                .fill(
                    .radialGradient(
                        colors: [.white, .init(white: 0.81)],
                        center: .topLeading,
                        startRadius: 0,
                        endRadius: 270
                    )
                )
                .overlay(Circle().strokeBorder(.white.opacity(0.65)))
                .frame(width: 212, height: 212)
                .offset(y: model.pressed ? 0 : -2)
            Capsule().fill(.tint).frame(width: 5, height: 19)
                .offset(y: -89)
                .rotationEffect(.degrees(model.angle))
            Circle()
                .fill(model.pressed ? Color.accentColor : .black.opacity(0.045))
                .overlay(Circle().strokeBorder(.black.opacity(0.08)))
                .frame(width: 132, height: 132)
            VStack(spacing: 4) {
                Text("\(model.angle, format: .number.precision(.fractionLength(0 ... 1)))°")
                    .font(.system(size: 32, weight: .medium, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).frame(width: 112)
                if model.pressed { Text("Pressed") } else { Text("Press") }
            }
            .foregroundStyle(model.pressed ? Color.white : .black.opacity(0.78))
        }
    }
}

private struct DialInteraction: NSViewRepresentable {
    let model: SimulatorModel

    func makeNSView(context _: Context) -> KnobView { KnobView(model: model) }
    func updateNSView(_: KnobView, context _: Context) {}
}

private final class KnobView: NSView {
    private let model: SimulatorModel
    private var lastPoint: CGPoint?
    private var pressing = false

    init(model: SimulatorModel) {
        self.model = model
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { nil }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    private func point(_ event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: point.x - bounds.midX, y: bounds.midY - point.y)
    }

    override func mouseDown(with event: NSEvent) {
        guard model.canTurn else { return }
        let current = point(event)
        lastPoint = current
        pressing = hypot(current.x, current.y) <= 66
        if pressing { model.press(true) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let previous = lastPoint else { return }
        let current = point(event)
        lastPoint = current
        if pressing {
            model.turn(current.x - previous.x)
        } else if hypot(previous.x, previous.y) > 12, hypot(current.x, current.y) > 12 {
            let cross = previous.x * current.y - previous.y * current.x
            let dot = previous.x * current.x + previous.y * current.y
            model.turn(atan2(cross, dot) * 180 / .pi)
        }
    }

    override func mouseUp(with _: NSEvent) {
        if pressing { model.press(false) }
        pressing = false
        lastPoint = nil
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        model.turn(-event.scrollingDeltaY)
    }
}
