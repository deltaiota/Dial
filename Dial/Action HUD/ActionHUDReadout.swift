import DialAdapterKit
import SFSafeSymbols
import SwiftUI

private struct HUDReadoutLine: View {
    let text: Text
    let width: CGFloat
    let fontSize: CGFloat
    var samples: [String] = []
    var isSubtitle = false
    @State private var widestRatio: CGFloat = 1

    var body: some View {
        let reserved = widestRatio
        let available = width
        let minimumScale: CGFloat = isSubtitle ? 0.7 : 0.55
        ZStack {
            text
            ForEach(samples.indices.prefix(8), id: \.self) { index in
                Text(verbatim: samples[index]).hidden().accessibilityHidden(true)
            }
        }
        .font(isSubtitle ? .system(size: fontSize, weight: .medium) : .system(size: fontSize, weight: .semibold, design: .rounded).monospacedDigit())
        .minimumScaleFactor(1)
        .lineLimit(1)
        // Keep the widest observed line until this HUD leaves the stage.
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width / available }) { ratio in
            if ratio > widestRatio { widestRatio = ratio }
        }
        .visualEffect { content, proxy in
            content.scaleEffect(1 / max(reserved, proxy.size.width / available))
        }
        .frame(width: width / minimumScale, height: fontSize * 1.2)
        .frame(width: width)
    }
}

struct ActionHUDReadout: View {
    let hud: ActionHUD
    let size: CGFloat

    var body: some View {
        switch hud {
        case let .gauge(gauge):
            let value = gauge.readout.map { Text(verbatim: $0) } ?? Text(gauge.value, format: .percent.precision(.fractionLength(0)))
            HUDReadoutLayout(size: size) {
                if let label = gauge.label, !label.isEmpty {
                    HUDReadoutLine(
                        text: Text(verbatim: label), width: size * 0.64, fontSize: max(10, size * 0.11),
                        samples: gauge.readoutSamples?.subtitles ?? [], isSubtitle: true
                    )
                    .foregroundStyle(.secondary)
                } else {
                    switch gauge.icon {
                    case let .symbol(symbol): ActionHUDSymbol(symbol: symbol, size: size * 0.22)
                    case let .volume(muted): VolumeSymbol(level: gauge.value, muted: muted, size: size * 0.22)
                    }
                }
            } detail: {
                HUDReadoutLine(text: value, width: size * 0.67, fontSize: size * 0.175, samples: gauge.readoutSamples?.values ?? [])
            }
            .accessibilityElement(children: .combine)
        case let .steps(symbol, detents):
            HUDReadoutLayout(size: size) {
                ActionHUDSymbol(symbol: symbol, size: size * 0.21)
            } detail: {
                Text("\(detents.position + 1) / \(detents.count)")
                    .font(.system(size: size * 0.13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .accessibilityLabel("Step \(detents.position + 1) of \(detents.count)")
            }
            .accessibilityElement(children: .combine)
        case let .symbol(symbol, label), let .rotation(symbol, _, label):
            ActionHUDSymbol(symbol: symbol, size: size * 0.34)
                .accessibilityLabel(Text(verbatim: label))
        case let .timeline(_, value, _, subtitle, samples), let .readout(value, subtitle, samples):
            HUDReadoutLayout(size: size, spacing: size * 0.03) {
                HUDReadoutLine(text: Text(verbatim: value), width: size * 0.7, fontSize: size * 0.155, samples: samples?.values ?? [])
            } detail: {
                if subtitle != nil || samples?.subtitles.isEmpty == false {
                    HUDReadoutLine(
                        text: Text(verbatim: subtitle ?? ""), width: size * 0.62, fontSize: max(10, size * 0.1),
                        samples: samples?.subtitles ?? [], isSubtitle: true
                    )
                    .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        case let .selector(items, index):
            let item = items[index]
            HUDReadoutLayout(size: size) {
                ActionHUDSymbol(symbol: item.symbol, size: min(28, size * 0.24))
            } detail: {
                Text(verbatim: item.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: item.name))
            .accessibilityValue(Text("\(index + 1) of \(items.count)"))
        case let .color(selection):
            ActionHUDColorReadout(selection: selection, size: size)
        case let .playback(state):
            playback(state)
        case let .mediaNotice(notice):
            let (symbol, title) = presentation(for: notice)
            HUDReadoutLayout(size: size) {
                ActionHUDSymbol(symbol: symbol, size: size * 0.2)
            } detail: {
                Text(title)
                    .font(.system(size: min(13, max(10, size * 0.105)), weight: .medium))
                    .lineLimit(2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
        }
    }

    private func playback(_ state: PlaybackState) -> some View {
        let elapsed = Self.timecode(state.position)
        let remaining = Self.timecode((state.duration - state.position).rounded(.up))
        let status: LocalizedStringKey = state.isPlaying ? "Playing" : "Paused"

        return HUDReadoutLayout(size: size, spacing: size * 0.035) {
            ActionHUDSymbol(symbol: state.isPlaying ? .playFill : .pauseFill, size: size * 0.145)
        } detail: {
            VStack(spacing: 0) {
                Text(verbatim: elapsed)
                    .font(.system(size: max(12, size * 0.14), weight: .semibold, design: .rounded))
                Text(verbatim: "−\(remaining)")
                    .font(.system(size: max(10, size * 0.095), weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .frame(width: size * 0.67)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(status))
        .accessibilityValue(Text("\(elapsed) elapsed, \(remaining) remaining"))
    }

    static func timecode(_ seconds: Double) -> String {
        let duration = Duration.seconds(max(0, seconds.rounded(.down)))
        return duration.formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    private func presentation(for notice: MediaNotice) -> (SFSymbol, LocalizedStringKey) {
        switch notice {
        case .needsAccess: (.lockFill, "Access needed")
        case .noPlayer: (.musicNote, "No player")
        case .multiplePlayers: (.rectangleStackFill, "Choose player")
        case .unsupported: (.slashCircleFill, "Unsupported")
        case .unavailable: (.exclamationmarkTriangleFill, "Unavailable")
        }
    }
}
