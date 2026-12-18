import DialAdapterKit
import SFSafeSymbols
import SwiftUI

struct ActionHUDReadout: View {
    let hud: ActionHUD
    let size: CGFloat

    var body: some View {
        switch hud {
        case let .gauge(gauge):
            let value = gauge.readout.map { Text(verbatim: $0) } ?? Text(gauge.value, format: .percent.precision(.fractionLength(0)))
            HUDReadoutLayout(size: size) {
                if let label = gauge.label, !label.isEmpty {
                    Text(verbatim: label)
                        .font(.system(size: max(10, size * 0.11), weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: size * 0.64)
                } else {
                    switch gauge.icon {
                    case let .symbol(symbol): ActionHUDSymbol(symbol: symbol, size: size * 0.22)
                    case let .volume(muted): VolumeSymbol(level: gauge.value, muted: muted, size: size * 0.22)
                    }
                }
            } detail: {
                value
                    .frame(maxWidth: size * 0.65)
                    .font(.system(size: size * 0.175, weight: .semibold, design: .rounded))
                    .monospacedDigit()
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
        case let .timeline(_, value, _, subtitle), let .readout(value, subtitle):
            HUDReadoutLayout(size: size, spacing: size * 0.03) {
                Text(verbatim: value)
                    .font(.system(size: size * 0.155, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.55)
                    .frame(maxWidth: size * 0.7)
            } detail: {
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.system(size: max(10, size * 0.1), weight: .medium))
                        .foregroundStyle(.secondary)
                        .truncationMode(.tail)
                        .frame(maxWidth: size * 0.62)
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
