@testable import Dial
import DialAdapterKit
import SwiftUI
import Testing

struct ActionHubColorTests {
    @Test func redUsesD50ReferenceValues() {
        let white = HubColor(space: .rgb, components: .init(repeating: 255)).converted(to: .lab)
        #expect(abs(white.components.y) < 0.001 && abs(white.components.z) < 0.001)
        let red = HubColor(space: .rgb, components: .init(255, 0, 0))
        let lab = red.converted(to: .lab).components
        #expect(abs(lab.x - 54.29) < 0.2)
        #expect(abs(lab.y - 80.81) < 0.2)
        #expect(abs(lab.z - 69.89) < 0.2)
        let xyz = red.converted(to: .xyz).components
        #expect(abs(xyz.x - 43.61) < 0.2)
        #expect(abs(xyz.y - 22.25) < 0.2)
        #expect(abs(xyz.z - 1.39) < 0.2)
    }

    @Test(arguments: HubColor.Space.allCases)
    func transparentColorSurvivesRoundTrip(_ space: HubColor.Space) {
        let source = HubColor(space: .rgb, components: .init(33, 118, 202), alpha: 0)
        let result = source.converted(to: space).converted(to: .rgb)
        #expect(result.alpha == 0)
        #expect(result.textColor == .black)
        for index in 0 ..< 3 {
            #expect(abs(result.components[index] - source.components[index]) < 0.2)
        }
    }

    @Test(arguments: HubColor.Space.allCases)
    func editingOnlyChangesTheSelectedChannel(_ space: HubColor.Space) {
        var selection = HubColorSelection(HubColor(turns: 0.6).converted(to: space))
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
        let wide = HubColor(space: .lab, components: .init(70, -110, 100))
        var selection = HubColorSelection(wide, original: wide, allowsAlpha: true)
        selection.setSpace(.rgb)
        selection.select(.alpha)
        selection.setFraction(0.5)
        selection.setSpace(.lab)
        #expect(selection.current.components == wide.components)
        #expect(selection.current.alpha == 0.5)
        #expect(selection.original == wide)
    }

    @Test func alphaIsOptionalAndDoesNotAlterTheReference() {
        var selection = HubColorSelection(.init(turns: 0.5))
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
}
