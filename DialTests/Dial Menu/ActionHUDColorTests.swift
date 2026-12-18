@testable import Dial
import DialAdapterKit
import SwiftUI
import Testing

struct ActionHUDColorTests {
    @Test func redUsesD50ReferenceValues() {
        let white = HUDColor(space: .rgb, components: .init(repeating: 255)).converted(to: .lab)
        #expect(abs(white.components.y) < 0.001 && abs(white.components.z) < 0.001)
        let red = HUDColor(space: .rgb, components: .init(255, 0, 0))
        let lab = red.converted(to: .lab).components
        #expect(abs(lab.x - 54.29) < 0.2)
        #expect(abs(lab.y - 80.81) < 0.2)
        #expect(abs(lab.z - 69.89) < 0.2)
        let xyz = red.converted(to: .xyz).components
        #expect(abs(xyz.x - 43.61) < 0.2)
        #expect(abs(xyz.y - 22.25) < 0.2)
        #expect(abs(xyz.z - 1.39) < 0.2)
    }

    @Test(arguments: HUDColor.Space.allCases)
    func transparentColorSurvivesRoundTrip(_ space: HUDColor.Space) {
        let source = HUDColor(space: .rgb, components: .init(33, 118, 202), alpha: 0)
        let result = source.converted(to: space).converted(to: .rgb)
        #expect(result.alpha == 0)
        #expect(result.textColor == .black)
        for index in 0 ..< 3 {
            #expect(abs(result.components[index] - source.components[index]) < 0.2)
        }
    }

    @Test(arguments: HUDColor.Space.allCases)
    func editingOnlyChangesTheSelectedChannel(_ space: HUDColor.Space) {
        var selection = HUDColorSelection(HUDColor(turns: 0.6).converted(to: space))
        selection.compare(true)
        let original = selection.current
        for channel in space.channels {
            selection.select(channel)
            let before = selection.current
            selection.setFraction(0.25)
            selection.rotate(degrees: -180)
            if channel == .hue {
                #expect(selection.current.value(channel) == 270)
            } else {
                #expect(selection.current.value(channel) == channel.range.lowerBound)
                selection.rotate(degrees: 720)
                #expect(selection.current.value(channel) == channel.range.upperBound)
            }
            for other in space.channels where other != channel {
                #expect(selection.current.value(other) == before.value(other))
            }
            #expect(selection.original == original)
        }
    }

    @Test func previewingRGBDoesNotClipALabReferenceOrLoseAlphaEdits() {
        let wide = HUDColor(space: .lab, components: .init(70, -110, 100))
        var selection = HUDColorSelection(wide, original: wide, allowsAlpha: true)
        selection.setSpace(.rgb)
        selection.select(.alpha)
        selection.setFraction(0.5)
        selection.setSpace(.lab)
        #expect(selection.current.components == wide.components)
        #expect(selection.current.alpha == 0.5)
        #expect(selection.original == wide)
    }

    @Test func alphaIsOptionalAndDoesNotAlterTheReference() {
        var selection = HUDColorSelection(.init(turns: 0.5))
        #expect(!selection.channels.contains(.alpha))
        selection.compare(true)
        selection.setAllowsAlpha(true)
        selection.select(.alpha)
        selection.rotate(degrees: -270)
        selection.setSpace(.lab)
        #expect(selection.channel == .alpha)
        #expect(selection.current.alpha == 0.25)
        #expect(selection.original?.alpha == 1)
        #expect(selection.current.components == selection.original?.components)
        selection.setAllowsAlpha(false)
        #expect(selection.channel == .lightness)
        #expect(selection.current.alpha == 0.25)
        selection.compare(false)
        #expect(selection.original == nil)
    }

    @Test func selectionFanKeepsItsExistingValuePositionsAndClampsEndpoints() {
        #expect(ActionHUDColorRingGeometry.selectionFanMarkerAngle(channel: .hue, fraction: 0) == -90)
        #expect(ActionHUDColorRingGeometry.selectionFanMarkerAngle(channel: .hue, fraction: 1) == 270)
        #expect(ActionHUDColorRingGeometry.selectionFanMarkerAngle(channel: .red, fraction: -1) == 126)
        #expect(ActionHUDColorRingGeometry.selectionFanMarkerAngle(channel: .red, fraction: 2) == 414)
    }

    @Test(arguments: [0.0, 0.25, 0.5, 0.75, 1.0])
    func boundedDialPanTurnsClockwiseAndSamplesTheSelectedValue(_ fraction: Double) {
        let rotation = ActionHUDColorRingGeometry.dialPanTrackRotation(channel: .red, fraction: fraction)
        #expect(rotation == -144 + 288 * fraction)
        #expect(abs(reversedRampSample(channel: .red, rotation: rotation) - fraction) < 0.000_001)
    }

    @Test func dialPanClampsBoundedValuesAndKeepsHueCrossingsContinuous() {
        #expect(ActionHUDColorRingGeometry.dialPanTrackRotation(channel: .alpha, fraction: -1) == -144)
        #expect(ActionHUDColorRingGeometry.dialPanTrackRotation(channel: .alpha, fraction: 2) == 144)

        let beforeCrossing = ActionHUDColorRingGeometry.dialPanTrackRotation(channel: .hue, fraction: 0.99)
        let wrappedTarget = ActionHUDColorRingGeometry.dialPanTrackRotation(channel: .hue, fraction: 0.01)
        let afterCrossing = DialMenuGeometry.nearestEquivalentAngle(wrappedTarget, relativeTo: beforeCrossing)
        #expect(abs(afterCrossing - 363.6) < 0.000_001)
        #expect(abs(reversedRampSample(channel: .hue, rotation: afterCrossing) - 0.01) < 0.000_001)

        let reverseTarget = ActionHUDColorRingGeometry.dialPanTrackRotation(channel: .hue, fraction: 0.99)
        let reverseCrossing = DialMenuGeometry.nearestEquivalentAngle(reverseTarget, relativeTo: wrappedTarget)
        #expect(abs(reverseCrossing + 3.6) < 0.000_001)
    }

    private func reversedRampSample(channel: HUDColor.Channel, rotation: Double) -> Double {
        let start = ActionHUDColorRingGeometry.startAngle(for: channel)
        let span = ActionHUDColorRingGeometry.span(for: channel)
        var clockwisePosition = (-90 - rotation - start).truncatingRemainder(dividingBy: 360)
        if clockwisePosition < 0 { clockwisePosition += 360 }
        let rampPosition = clockwisePosition / span
        let sample = 1 - rampPosition
        return channel == .hue && sample == 1 ? 0 : sample
    }
}
