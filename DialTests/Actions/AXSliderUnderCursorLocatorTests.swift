import ApplicationServices
@testable import Dial
import Testing

@MainActor
struct AXSliderUnderCursorLocatorTests {
    @Test func acceptsSliderAndNestedThumbOrTrackHits() {
        let slider = Node(
            role: kAXSliderRole as String,
            enabled: true,
            frame: CGRect(x: 10, y: 20, width: 200, height: 24),
            valueSettable: true
        )
        let thumb = Node(role: kAXValueIndicatorRole as String, parent: slider)
        let nestedTrack = Node(role: "AXGroup", parent: Node(role: "AXGroup", parent: slider))
        let point = CGPoint(x: 80, y: 30)

        #expect(locate(hit: slider, at: point) === slider)
        #expect(locate(hit: thumb, at: point) === slider)
        #expect(locate(hit: nestedTrack, at: point) === slider)
    }

    @Test func rejectsDisabledAndReadOnlySliders() {
        let disabled = Node(
            role: kAXSliderRole as String,
            enabled: false,
            frame: CGRect(x: 0, y: 0, width: 100, height: 20),
            valueSettable: true
        )
        let readOnly = Node(
            role: kAXSliderRole as String,
            enabled: true,
            frame: CGRect(x: 0, y: 0, width: 100, height: 20),
            valueSettable: false
        )

        #expect(locate(hit: disabled, at: CGPoint(x: 50, y: 10)) == nil)
        #expect(locate(hit: readOnly, at: CGPoint(x: 50, y: 10)) == nil)
    }

    @Test func rejectsUnrelatedControlHierarchy() {
        let window = Node(role: kAXWindowRole as String)
        let group = Node(role: kAXGroupRole as String, parent: window)
        let button = Node(role: kAXButtonRole as String, parent: group)

        #expect(locate(hit: button, at: CGPoint(x: 50, y: 10)) == nil)
    }

    @Test func rejectsHitOutsideSliderBounds() {
        let slider = Node(
            role: kAXSliderRole as String,
            enabled: true,
            frame: CGRect(x: 10, y: 10, width: 100, height: 20),
            valueSettable: true
        )

        #expect(locate(hit: slider, at: CGPoint(x: 9, y: 20)) == nil)
        #expect(locate(hit: slider, at: CGPoint(x: 111, y: 20)) == nil)
    }

    @Test func rejectsStaleHitWhenSecondHitTestChangesTarget() {
        let first = Node(
            role: kAXSliderRole as String,
            enabled: true,
            frame: CGRect(x: 0, y: 0, width: 100, height: 20),
            valueSettable: true
        )
        let second = Node(
            role: kAXSliderRole as String,
            enabled: true,
            frame: first.frame,
            valueSettable: true
        )
        var hits = [first, second]
        let lookup = makeLookup { hits.removeFirst() }

        #expect(AXSliderUnderCursorLocator.slider(at: CGPoint(x: 50, y: 10), using: lookup) == nil)
    }

    @Test func rejectsSliderThatBecomesDisabledDuringValidation() {
        let slider = Node(
            role: kAXSliderRole as String,
            enabled: true,
            frame: CGRect(x: 0, y: 0, width: 100, height: 20),
            valueSettable: true
        )
        var hitCount = 0
        let lookup = makeLookup {
            hitCount += 1
            if hitCount == 2 { slider.enabled = false }
            return slider
        }

        #expect(AXSliderUnderCursorLocator.slider(at: CGPoint(x: 50, y: 10), using: lookup) == nil)
    }

    @Test func labelUsesNonemptyTitleThenDescription() {
        #expect(AXSliderUnderCursorLocator.safeLabel(title: "  Volume \n", description: "Level") == "Volume")
        #expect(AXSliderUnderCursorLocator.safeLabel(title: " \n", description: "  Level  ") == "Level")
        #expect(AXSliderUnderCursorLocator.safeLabel(title: nil, description: "\t") == nil)
    }

    private func locate(hit: Node, at point: CGPoint) -> Node? {
        AXSliderUnderCursorLocator.slider(at: point, using: makeLookup { hit })
    }

    private func makeLookup(
        hitTest: @escaping () -> Node
    ) -> AXSliderUnderCursorLocator.Lookup<Node> {
        AXSliderUnderCursorLocator.Lookup(
            hitTest: { _ in hitTest() },
            parent: { $0.parent },
            role: { $0.role },
            isEnabled: { $0.enabled },
            frame: { $0.frame },
            isValueSettable: { $0.valueSettable },
            areEqual: { $0 === $1 }
        )
    }

    private final class Node {
        let role: String
        let parent: Node?
        var enabled: Bool?
        let frame: CGRect
        let valueSettable: Bool

        init(
            role: String,
            parent: Node? = nil,
            enabled: Bool? = nil,
            frame: CGRect = .zero,
            valueSettable: Bool = false
        ) {
            self.role = role
            self.parent = parent
            self.enabled = enabled
            self.frame = frame
            self.valueSettable = valueSettable
        }
    }
}
