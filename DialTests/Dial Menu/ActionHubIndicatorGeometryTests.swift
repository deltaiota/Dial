@testable import Dial
import Foundation
import Testing

struct ActionHubIndicatorGeometryTests {
    @Test(arguments: [0.0001, 0.01, 0.25, 0.5, 0.99, 0.9999, 1], [false, true])
    func roundCapsStaySeparated(_ progress: Double, half: Bool) {
        let arc = ActionHubArcGeometry(progress: progress, half: half)
        #expect(arc.filledEnd > arc.start)
        #expect(arc.remainingStart <= 0.75)
        #expect(abs(arc.remainingStart - arc.filledEnd - ActionHubArcGeometry.gap) < 1e-12)
        #expect(sin(.pi * (arc.remainingStart - arc.filledEnd)) > 0.06)
        #expect(arc.full == (progress == 1))
    }

    @Test func continuousEndpointDisksStayInsideTheSweep() {
        let empty = ActionHubArcGeometry(progress: 0)
        #expect(empty.empty && empty.filledEnd == 0 && empty.remainingStart > 0)
        for half in [false, true] {
            let full = ActionHubArcGeometry(progress: 1, half: half)
            #expect(full.full && full.remainingStart == 0.75)
            #expect(full.filledEnd < full.remainingStart)
        }
    }

    @Test(arguments: [-1.0, -0.0001, 0, 0.0001, 1])
    func bipolarNeutralHasNoEndpointDisk(_ value: Double) {
        let left = ActionHubArcGeometry(progress: -value, half: true)
        let right = ActionHubArcGeometry(progress: value, half: true)
        #expect(left.empty == (value >= 0))
        #expect(right.empty == (value <= 0))
        for half in [left, right] where half.empty {
            #expect(half.start == half.remainingStart)
            #expect(half.start > 0.375)
        }
    }
}
