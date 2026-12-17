import AppKit
import SwiftUI

struct HubColor: Equatable {
    enum Space: String, CaseIterable {
        case hsb = "HSB"
        case rgb = "sRGB"
        case lab = "CIE L*a*b*"
        case xyz = "CIE XYZ"

        var channels: [Channel] {
            switch self {
            case .hsb: [.hue, .saturation, .brightness]
            case .rgb: [.red, .green, .blue]
            case .lab: [.lightness, .labA, .labB]
            case .xyz: [.cieX, .cieY, .cieZ]
            }
        }

        fileprivate var profile: CGColorSpace {
            switch self {
            case .hsb, .rgb: Self.sRGB
            case .lab: Self.cieLab
            case .xyz: Self.cieXYZ
            }
        }

        private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        /// ColorSync maps the 255-unit ICC chroma span onto the declared range. Keep neutral at zero.
        private static let cieLab = CGColorSpace(
            labWhitePoint: [0.9642, 1, 0.8249], blackPoint: nil, range: [-127.5, 127.5, -127.5, 127.5]
        )!
        private static let cieXYZ = CGColorSpace(name: CGColorSpace.genericXYZ)!
    }

    enum Channel: String {
        case hue = "H", saturation = "S", brightness = "B"
        case red = "R", green = "G", blue
        case lightness = "L*", labA = "a*", labB = "b*"
        case cieX = "X", cieY = "Y", cieZ = "Z", alpha = "α"

        var label: String { self == .blue ? "B" : rawValue }

        var range: ClosedRange<Double> {
            switch self {
            case .hue: 0 ... 360
            case .red, .green, .blue: 0 ... 255
            case .labA, .labB: -127.5 ... 127.5
            default: 0 ... 100
            }
        }

        fileprivate var index: Int {
            switch self {
            case .hue, .red, .lightness, .cieX: 0
            case .saturation, .green, .labA, .cieY: 1
            case .brightness, .blue, .labB, .cieZ: 2
            case .alpha: 3
            }
        }
    }

    let space: Space
    private(set) var components: SIMD3<Double>
    private(set) var alpha: Double

    init(space: Space, components: SIMD3<Double>, alpha: Double = 1) {
        self.space = space
        self.components = components
        self.alpha = alpha
    }

    init(turns: Double, saturation: Double = 1, brightness: Double = 1) {
        self.init(space: .hsb, components: .init((turns - floor(turns)) * 360, saturation * 100, brightness * 100))
    }

    private var opaque: CGColor {
        if space == .hsb {
            return NSColor(hue: components.x / 360, saturation: components.y / 100, brightness: components.z / 100, alpha: 1).cgColor
        }
        let values = components / (space == .rgb ? 255 : space == .xyz ? 100 : 1)
        return CGColor(colorSpace: space.profile, components: [values.x, values.y, values.z, 1])!
    }

    func converted(to target: Space) -> Self {
        guard space != target else { return self }
        // Keep alpha separate: even a fully transparent sample must retain its color.
        let converted = opaque.converted(to: target.profile, intent: .relativeColorimetric, options: nil)!
        if target == .hsb {
            let rgb = NSColor(cgColor: converted)!
            return Self(space: .hsb, components: .init(rgb.hueComponent * 360, rgb.saturationComponent * 100, rgb.brightnessComponent * 100), alpha: alpha)
        }
        let channels = converted.components!
        let scale: Double = target == .rgb ? 255 : target == .xyz ? 100 : 1
        return Self(space: target, components: SIMD3(channels[0], channels[1], channels[2]) * scale, alpha: alpha)
    }

    var color: Color {
        switch space {
        case .rgb, .hsb: Color(cgColor: opaque)
        case .lab, .xyz: Color(cgColor: opaque.converted(to: Space.rgb.profile, intent: .relativeColorimetric, options: nil)!)
        }
    }

    func value(_ channel: Channel) -> Double {
        channel == .alpha ? alpha * 100 : components[channel.index]
    }

    func changing(_ channel: Channel, to value: Double) -> Self {
        var result = self
        let bounded = min(channel.range.upperBound, max(channel.range.lowerBound, value))
        if channel == .alpha {
            result.alpha = bounded / 100
        } else {
            result.components[channel.index] = channel == .hue && bounded == 360 ? 0 : bounded
        }
        return result
    }

    func readout(_ channel: Channel) -> Text {
        let number = value(channel)
        switch channel {
        case .hue:
            return Text(verbatim: "\(Int(number.rounded()) % 360)°")
        case .alpha, .saturation, .brightness:
            return Text(number / 100, format: .percent.precision(.fractionLength(0)))
        case .red, .green, .blue:
            return Text(number, format: .number.precision(.fractionLength(0)))
        default:
            return Text(number, format: .number.precision(.fractionLength(0 ... 1)))
        }
    }
}

struct HubColorSelection {
    // Conversion to a smaller gamut is only a preview until that space is edited.
    private var source: HubColor
    private var reference: HubColor?
    private(set) var current: HubColor
    private(set) var original: HubColor?
    private(set) var channel: HubColor.Channel
    private(set) var allowsAlpha: Bool

    init(_ sample: HubColor, original: HubColor? = nil, allowsAlpha: Bool = false) {
        self.source = sample
        self.reference = original
        self.current = sample
        self.original = original?.converted(to: sample.space)
        self.channel = sample.space.channels[0]
        self.allowsAlpha = allowsAlpha
    }

    var channels: [HubColor.Channel] {
        allowsAlpha ? current.space.channels + [.alpha] : current.space.channels
    }

    var fraction: Double {
        let range = channel.range
        return min(1, max(0, (current.value(channel) - range.lowerBound) / (range.upperBound - range.lowerBound)))
    }

    mutating func select(_ channel: HubColor.Channel) {
        precondition(channels.contains(channel))
        self.channel = channel
    }

    mutating func setSpace(_ space: HubColor.Space) {
        guard current.space != space else { return }
        current = source.converted(to: space)
        original = reference?.converted(to: space)
        if channel != .alpha { channel = space.channels[0] }
    }

    mutating func setAllowsAlpha(_ enabled: Bool) {
        allowsAlpha = enabled
        if !enabled, channel == .alpha { channel = current.space.channels[0] }
    }

    mutating func compare(_ enabled: Bool) {
        reference = enabled ? source : nil
        original = enabled ? current : nil
    }

    mutating func setFraction(_ fraction: Double) {
        let range = channel.range
        let value = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
        current = current.changing(channel, to: value)
        source = channel == .alpha ? source.changing(.alpha, to: value) : current
    }

    mutating func rotate(degrees: Double) {
        let next = fraction + degrees / 360
        setFraction(channel == .hue ? next - floor(next) : next)
    }
}
