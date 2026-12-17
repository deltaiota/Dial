import Foundation
import SFSafeSymbols

enum ActionHUD {
    case gauge(ActionGauge)
    case steps(symbol: SFSymbol, detents: ActionDetents)
    case hue(ActionHue, original: ActionHue? = nil)
    case symbol(SFSymbol, label: String)
    case readout(value: String, subtitle: String?)
    case playback(PlaybackState)
    case mediaNotice(MediaNotice)

    var usesOuterPlate: Bool {
        if case .hue = self { return true }
        return false
    }
}

struct ActionGauge {
    let value: Float
    let symbol: SFSymbol
    let muted: Bool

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

struct ActionHue {
    let turns: Double
    let saturation: Double
    let brightness: Double

    init(turns: Double, saturation: Double = 1, brightness: Double = 1) {
        self.turns = turns - floor(turns)
        self.saturation = saturation
        self.brightness = brightness
    }

    var degrees: Int { Int((turns * 360).rounded()) % 360 }
}
