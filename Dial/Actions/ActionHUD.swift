import AppKit
import SFSafeSymbols
import SwiftUI

struct ActionGauge: View {
    let value: Float
    let symbol: SFSymbol
    let muted: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    static func volume(_ output: any VolumeOutput) -> Self? {
        guard let level = output.volume, level.isFinite else { return nil }
        let muted = output.muted == true
        let icon: SFSymbol = switch level {
        case ...0: .speakerFill
        case ..<0.34: .speakerWave1Fill
        case ..<0.67: .speakerWave2Fill
        default: .speakerWave3Fill
        }
        return Self(value: min(1, max(0, level)), symbol: muted ? .speakerSlashFill : icon, muted: muted)
    }

    var body: some View {
        let progress = muted ? AnyShapeStyle(Color.gray) : ThemeColorController.shared.accentStyle
        ZStack {
            Circle()
                .stroke(.primary.opacity(contrast == .increased ? 0.2 : 0.09), lineWidth: 5)
                .overlay {
                    Circle()
                        .trim(from: 0, to: CGFloat(value))
                        .stroke(progress, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(12)
            VStack(spacing: 5) {
                Image(systemSymbol: symbol)
                    .font(.system(size: 27, weight: .medium))
                    .frame(height: 34)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: muted)
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
        .frame(width: 144, height: 144)
        .background {
            if reduceTransparency {
                Circle().fill(.windowBackground)
            } else if #available(macOS 26, *) {
                Color.clear.glassEffect(.regular, in: Circle())
            } else {
                Circle().fill(.regularMaterial)
            }
        }
        .overlay {
            if contrast == .increased {
                Circle().strokeBorder(.primary.opacity(0.5), lineWidth: 1)
            }
        }
        .padding(Self.shadowPadding)
    }

    fileprivate static let shadowPadding: CGFloat = 16
}

@MainActor
final class ActionHUD {
    private var panel: NSPanel?
    private var fadingOut = false
    private var dismiss: Task<Void, Never>?

    func show(_ gauge: ActionGauge) {
        dismiss?.cancel()
        if let view = panel?.contentView as? NSHostingView<ActionGauge> {
            view.rootView = gauge
        }
        let window = panel ?? makePanel(gauge)
        let entering = !window.isVisible
        if entering {
            let cursor = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main
            else { return }
            let frame = screen.visibleFrame
            window.setFrameOrigin(NSPoint(
                x: frame.midX - window.frame.width / 2,
                y: frame.minY + 48 - ActionGauge.shadowPadding
            ))
            window.alphaValue = 0
            window.orderFrontRegardless()
        }
        if entering || fadingOut { fade(window, to: 1) }
        fadingOut = false
        dismiss = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.fadingOut = true
            self?.fade(window, to: 0)
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        dismiss?.cancel()
        dismiss = nil
        panel?.orderOut(nil)
    }

    private func fade(_ panel: NSPanel, to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.08 : 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = alpha
        }
    }

    private func makePanel(_ gauge: ActionGauge) -> NSPanel {
        let view = NSHostingView(rootView: gauge)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: view.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.hasShadow = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = view
        self.panel = panel
        return panel
    }
}
