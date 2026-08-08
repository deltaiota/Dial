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
}
