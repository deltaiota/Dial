import Foundation
import SFSafeSymbols
import SwiftUI

struct ActionGauge {
    let value: Float
    let symbol: SFSymbol
    let muted: Bool

    @MainActor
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
}

enum ActionHUD {
    case gauge(ActionGauge)
    case steps(symbol: SFSymbol, position: Int, count: Int)
    case hue(Double)
    case playback(PlaybackState)
    case mediaNotice(MediaNotice)

    var usesOuterPlate: Bool {
        if case .hue = self { return true }
        return false
    }
}

private struct MediaNoticePresentation {
    let symbol: SFSymbol
    let title: LocalizedStringKey

    init(_ notice: MediaNotice) {
        switch notice {
        case .needsAccess:
            self.init(symbol: .lockFill, title: "Access needed")
        case .noPlayer:
            self.init(symbol: .musicNote, title: "No player")
        case .multiplePlayers:
            self.init(symbol: .rectangleStackFill, title: "Choose player")
        case .unsupported:
            self.init(symbol: .slashCircleFill, title: "Unsupported")
        case .unavailable:
            self.init(symbol: .exclamationmarkTriangleFill, title: "Unavailable")
        }
    }

    private init(symbol: SFSymbol, title: LocalizedStringKey) {
        self.symbol = symbol
        self.title = title
    }
}

struct ActionTrack: View {
    let hud: ActionHUD
    let size: CGFloat
    let accent: AnyShapeStyle
    @Environment(\.colorSchemeContrast) private var contrast

    private var track: Color { .primary.opacity(contrast == .increased ? 0.28 : 0.13) }

    var body: some View {
        let inset = size * 0.095
        switch hud {
        case let .gauge(gauge):
            ActionHubArc(
                progress: Double(gauge.value),
                lineWidth: size * 0.042,
                track: AnyShapeStyle(track),
                fill: gauge.muted ? AnyShapeStyle(Color.gray) : accent
            )
            .padding(inset)
        case let .steps(_, position, count):
            let radius = size / 2 - inset
            let dot = count > 0 ? min(size * 0.065, 2 * .pi * radius / CGFloat(count) * 0.65) : 0
            ActionHubSteps(
                position: position,
                count: count,
                radius: radius,
                dotSize: dot,
                track: AnyShapeStyle(track),
                fill: accent
            )
        case let .playback(state):
            ActionHubArc(
                progress: state.position / state.duration,
                lineWidth: size * 0.042,
                track: AnyShapeStyle(track),
                fill: accent
            )
            .padding(inset)
        case .hue, .mediaNotice:
            EmptyView()
        }
    }
}

struct ActionHUDReadout: View {
    let hud: ActionHUD
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch hud {
        case let .gauge(gauge):
            ActionHubReadout(size: size) {
                symbol(gauge.symbol)
            } detail: {
                Text(gauge.value, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: size * 0.16, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        case let .steps(symbol, _, _):
            ActionHubReadout(size: size) {
                self.symbol(symbol)
            } detail: {
                EmptyView()
            }
        case let .hue(hue):
            ActionHubReadout(size: size) {
                Circle()
                    .fill(Color(hue: hue, saturation: 1, brightness: 1))
                    .frame(width: size * 0.45, height: size * 0.45)
            } detail: {
                Text(Measurement(value: hue * 360, unit: UnitAngle.degrees), format: .measurement(
                    width: .narrow,
                    usage: .asProvided,
                    numberFormatStyle: .number.precision(.fractionLength(0))
                ))
                .monospacedDigit()
            }
        case let .playback(state):
            playback(state)
        case let .mediaNotice(notice):
            let presentation = MediaNoticePresentation(notice)
            ActionHubReadout(size: size, spacing: size * 0.035) {
                symbol(presentation.symbol, size: min(24, size * 0.2))
            } detail: {
                Text(presentation.title)
                    .font(.system(size: min(12, max(10, size * 0.1)), weight: .medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(presentation.title))
        }
    }

    private func playback(_ state: PlaybackState) -> some View {
        let elapsed = Self.timecode(state.position)
        let remaining = Self.timecode(max(0, state.duration - state.position))
        let status: LocalizedStringKey = state.isPlaying ? "Playing" : "Paused"

        return ActionHubReadout(size: size, spacing: max(1, size * 0.025)) {
            symbol(state.isPlaying ? .playFill : .pauseFill, size: min(20, max(14, size * 0.15)))
        } detail: {
            VStack(spacing: 0) {
                Text(verbatim: elapsed)
                    .font(.system(size: min(17, max(12, size * 0.135)), weight: .semibold, design: .rounded))
                Text(verbatim: "−\(remaining)")
                    .font(.system(size: min(11, max(9, size * 0.09)), weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(status))
        .accessibilityValue(Text("\(elapsed) elapsed, \(remaining) remaining"))
    }

    private func symbol(_ symbol: SFSymbol, size requestedSize: CGFloat? = nil) -> some View {
        let iconSize = requestedSize ?? min(28, size * 0.24)
        return Image(systemSymbol: symbol)
            .font(.system(size: iconSize, weight: .semibold))
            .frame(width: 32, height: iconSize + 4)
            .foregroundStyle(.primary)
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .animation(.easeOut(duration: 0.16), value: symbol)
    }

    private static func timecode(_ seconds: Double) -> String {
        let wholeSeconds = Int(min(seconds.rounded(.down), 9_000_000_000_000_000_000))
        let hours = wholeSeconds / 3600
        let minutes = wholeSeconds / 60 % 60
        let seconds = wholeSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

struct HueRing: View {
    let hue: Double
    let thickness: CGFloat
    let diameter: CGFloat

    private static let spectrum = AngularGradient(
        colors: (0 ... 12).map { Color(hue: Double($0) / 12, saturation: 1, brightness: 1) },
        center: .center
    )

    var body: some View {
        ZStack {
            Circle().strokeBorder(Self.spectrum, lineWidth: thickness - 12).padding(6)
            Circle()
                .fill(Color(hue: hue, saturation: 1, brightness: 1))
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                .frame(width: thickness - 8, height: thickness - 8)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .offset(x: (diameter - thickness) / 2)
                .rotationEffect(.degrees(360 * hue))
        }
        .rotationEffect(.degrees(-90))
    }
}
