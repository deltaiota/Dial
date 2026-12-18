import DialAdapterKit
import Foundation
import SFSafeSymbols

enum ActionHUD {
    case gauge(ActionGauge)
    case steps(symbol: SFSymbol, detents: ActionDetents)
    case color(HUDColorSelection)
    case selector(items: [DialAdapterChoice], selectedIndex: Int)
    case symbol(SFSymbol, label: String)
    case readout(value: String, subtitle: String?)
    case timeline(progress: Double, timecode: String, markers: [Double], subtitle: String?)
    case playback(PlaybackState)
    case mediaNotice(MediaNotice)

    static func adapter(_ output: DialAdapterOutput, action: DialAction) -> Self? {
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
        case let .gauge(progress, value):
            guard (0 ... 1).contains(progress), !value.isEmpty else { return nil }
            return .gauge(.init(value: Float(progress), symbol: action.symbol, muted: false, readout: value, label: output.displaySubtitle))
        case let .bipolar(progress, value):
            guard (-1 ... 1).contains(progress), !value.isEmpty else { return nil }
            return .gauge(.init(value: Float(progress), symbol: action.symbol, muted: false, readout: value, label: output.displaySubtitle, bipolar: true))
        case let .timeline(progress, timecode, markers):
            guard (0 ... 1).contains(progress), !timecode.isEmpty, markers.count <= 96,
                  markers.allSatisfy({ (0 ... 1).contains($0) }) else { return nil }
            let ordered = zip(markers, markers.dropFirst()).contains(where: >) ? markers.sorted() : markers
            return .timeline(progress: progress, timecode: timecode, markers: ordered, subtitle: output.displaySubtitle)
        case let .steps(position, count):
            guard (1 ... 36).contains(count) else { return nil }
            return .steps(symbol: action.symbol, detents: .init(position: position, count: count))
        case .symbol: return .symbol(action.symbol, label: action.name)
        case nil:
            guard let value = output.displayValue, !value.isEmpty else { return nil }
            return .readout(value: value, subtitle: output.displaySubtitle)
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
    let symbol: SFSymbol
    let muted: Bool
    var readout: String?
    var label: String?
    var bipolar = false

    @MainActor
    static func volume(_ output: any VolumeOutput) -> Self? {
        guard let level = output.volume, level.isFinite else { return nil }
        return volume(level: level, muted: output.muted == true)
    }

    static func volume(level: Float, muted: Bool) -> Self {
        let icon: SFSymbol = switch level {
        case ...0: .speakerFill
        case ..<0.34: .speakerWave1Fill
        case ..<0.67: .speakerWave2Fill
        default: .speakerWave3Fill
        }
        return Self(value: min(1, max(0, level)), symbol: muted ? .speakerSlashFill : icon, muted: muted)
    }
}

struct ActionDetents {
    let position: Int
    let count: Int

    init(position: Int, count: Int) {
        precondition(count > 0)
        self.count = count
        let remainder = position % count
        self.position = remainder < 0 ? remainder + count : remainder
    }
}
