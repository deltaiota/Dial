import CoreFoundation
@testable import Dial
import Testing

struct DialMenuGeometryTests {
    @Test func fullRotationContinuesForwardAcrossWrap() {
        let count = 5
        let beforeWrap = DialMenuGeometry.angle(selectionPosition: 4, actionCount: count)
        let afterWrap = DialMenuGeometry.angle(selectionPosition: 5, actionCount: count)

        #expect(afterWrap - beforeWrap == 72)
    }

    @Test func reverseRotationContinuesBackwardAcrossWrap() {
        let count = 5
        let beforeWrap = DialMenuGeometry.angle(selectionPosition: 0, actionCount: count)
        let afterWrap = DialMenuGeometry.angle(selectionPosition: -1, actionCount: count)

        #expect(afterWrap - beforeWrap == -72)
    }

    @Test func iconsAreDistributedAroundRing() {
        let top = DialMenuGeometry.iconOffset(index: 0, actionCount: 4, radius: 50)
        let right = DialMenuGeometry.iconOffset(index: 1, actionCount: 4, radius: 50)
        let bottom = DialMenuGeometry.iconOffset(index: 2, actionCount: 4, radius: 50)

        #expect(abs(top.width) < 0.0001)
        #expect(abs(top.height + 50) < 0.0001)
        #expect(abs(right.width - 50) < 0.0001)
        #expect(abs(right.height) < 0.0001)
        #expect(abs(bottom.width) < 0.0001)
        #expect(abs(bottom.height - 50) < 0.0001)
    }

    @Test func selectionBandIsInsetFromBothRingEdges() {
        let band = DialMenuGeometry.selectionBand(
            outerRadius: 100,
            ringThickness: 44,
            edgePadding: 5
        )

        #expect(band.centerlineRadius == 78)
        #expect(band.lineWidth == 34)
        #expect(band.centerlineRadius + band.lineWidth / 2 == 95)
        #expect(band.centerlineRadius - band.lineWidth / 2 == 61)
    }
}
