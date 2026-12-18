import DialAdapterKit
import Foundation
import SFSafeSymbols

enum ActionHUD {
    case gauge(ActionGauge)
    case steps(symbol: SFSymbol, detents: ActionDetents)
    case rotation(symbol: SFSymbol, degrees: Double, label: String)
    case color(HUDColorSelection)
    case selector(items: [DialAdapterChoice], selectedIndex: Int)
    case symbol(SFSymbol, label: String)
    case readout(value: String, subtitle: String?, samples: DialAdapterOutput.ReadoutSamples? = nil)
    case timeline(progress: Double, timecode: String, markers: [Double], subtitle: String?, samples: DialAdapterOutput.ReadoutSamples? = nil)
    case playback(PlaybackState)
    case mediaNotice(MediaNotice)

    static func adapter(_ output: DialAdapterOutput, action: DialAction) -> Self? {
        func gauge(_ style: ActionGauge.Style, _ progress: Double, _ value: String) -> Self? {
            let minimum = style == .bipolar ? -1.0 : 0.0
            guard (minimum ... 1).contains(progress), !value.isEmpty else { return nil }
            return .gauge(.init(
                value: Float(progress), icon: .symbol(action.symbol), readout: value,
                label: output.displaySubtitle, style: style, readoutSamples: output.readoutSamples
            ))
        }

        switch output.feedback {
        case let .color(current, original, channel):
            var selection = HUDColorSelection(current, original: original, allowsAlpha: channel == .alpha)
            guard selection.channels.contains(channel) else { return nil }
            selection.select(channel)
            return .color(selection)
        case let .selector(items, index):
            guard items.indices.contains(index), items.count <= DialRingLayout.capacity,
                  items.allSatisfy({ !$0.name.isEmpty }) else { return nil }
            return .selector(items: items, selectedIndex: index)
        case let .gauge(progress, value): return gauge(.progress, progress, value)
        case let .remaining(progress, value): return gauge(.remaining, progress, value)
        case let .position(progress, value): return gauge(.position, progress, value)
        case let .bipolar(progress, value): return gauge(.bipolar, progress, value)
        case let .rotation(degrees):
            guard degrees.isFinite else { return nil }
            return .rotation(symbol: action.symbol, degrees: degrees, label: action.name)
        case let .timeline(progress, timecode, markers):
            guard (0 ... 1).contains(progress), !timecode.isEmpty, markers.count <= 96,
                  markers.allSatisfy({ (0 ... 1).contains($0) }) else { return nil }
            let ordered = zip(markers, markers.dropFirst()).contains(where: >) ? markers.sorted() : markers
            return .timeline(progress: progress, timecode: timecode, markers: ordered, subtitle: output.displaySubtitle, samples: output.readoutSamples)
        case let .steps(position, count):
            guard (1 ... 36).contains(count) else { return nil }
            return .steps(symbol: action.symbol, detents: .init(position: position, count: count))
        case let .boundedSteps(position, count):
            guard (1 ... 36).contains(count) else { return nil }
            return .steps(symbol: action.symbol, detents: .init(position: position, count: count, wraps: false))
        case .symbol:
            if let item = output.symbolOverride { return .symbol(item.symbol, label: item.name) }
            return .symbol(action.symbol, label: action.name)
        case nil:
            guard let value = output.displayValue, !value.isEmpty else { return nil }
            return .readout(value: value, subtitle: output.displaySubtitle, samples: output.readoutSamples)
        }
    }

    var usesOuterPlate: Bool {
        switch self {
        case .color, .selector: true
        default: false
        }
    }
}

struct ActionGauge {
    let value: Float
    enum Icon {
        case volume(muted: Bool)
        case symbol(SFSymbol)
    }

    let icon: Icon
    var muted: Bool {
        if case .volume(muted: true) = icon { return true }
        return false
    }

    var readout: String?
    var label: String?
    enum Style { case progress, remaining, position, bipolar }
    var style: Style = .progress
    var readoutSamples: DialAdapterOutput.ReadoutSamples?

    func reachedDetent(from previous: Float?) -> Bool {
        guard value != previous else { return false }
        if value == 1 || value == (style == .bipolar ? -1 : 0) { return true }
        guard style == .bipolar, let previous, previous != 0 else { return false }
        return value == 0 || value.sign != previous.sign
    }

    @MainActor
    static func volume(_ output: any VolumeOutput) -> Self? {
        guard let level = output.volume, level.isFinite else { return nil }
        return volume(level: level, muted: output.muted == true)
    }

    static func volume(level: Float, muted: Bool) -> Self {
        Self(value: min(1, max(0, level)), icon: .volume(muted: muted))
    }
}

struct ActionDetents {
    let position: Int
    let count: Int

    let wraps: Bool

    init(position: Int, count: Int, wraps: Bool = true) {
        precondition(count > 0)
        self.count = count
        self.wraps = wraps
        if wraps {
            let remainder = position % count
            self.position = remainder < 0 ? remainder + count : remainder
        } else {
            self.position = min(max(0, position), count - 1)
        }
    }
}
