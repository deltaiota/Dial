@testable import Dial
import Testing

@MainActor
struct AdjustUnderCursorActionControllerTests {
    @Test func idleBetweenFreeTurnsReleasesBothMissAndHit() async throws {
        let first = Slider(value: 0.25)
        let second = Slider(value: 0.5)
        final class Pointer { var hovered: Slider? }
        let pointer = Pointer()
        let executor = SystemActionExecutor(adjustUnderCursor: .init { pointer.hovered })
        let router = ActionRouter(systemExecutor: executor)
        let action = try #require(SystemActionCatalog.defaults.first { $0.id == SystemActionCatalog.adjustUnderCursorID })
        let app = "com.example.SliderUnderCursor"
        let original = router.profiles.applications[app]
        defer {
            router.handle(.cancelled)
            if let original { router.updateProfile(original, for: app) } else { router.removeProfile(for: app) }
        }
        router.updateProfile(.init(actions: [action], activeIDs: [action.id], mediaDestination: .automatic), for: app)
        router.applicationDidChange(to: app)
        let turn = DialInteraction.rotation(delta: 45, velocity: 0)
        router.handle(turn)
        pointer.hovered = first
        router.handle(turn)
        #expect(first.values.isEmpty)
        try await Task.sleep(for: .milliseconds(230))
        router.handle(turn)
        pointer.hovered = second
        router.handle(turn)
        #expect(first.values == [0.375, 0.5])
        #expect(second.values.isEmpty)
        try await Task.sleep(for: .milliseconds(230))
        router.handle(turn)
        #expect(second.values == [0.625])
    }

    @Test func targetIsPinnedUntilTurnEnds() {
        let first = Slider(value: 0.25)
        let second = Slider(value: 0.75)
        var lookups = 0
        var controller = AdjustUnderCursorActionController {
            lookups += 1
            return lookups == 1 ? first : second
        }

        #expect(controller.perform(.rotation(delta: 90, velocity: 0)) == 0.5)
        #expect(controller.perform(.rotation(delta: 90, velocity: 0)) == 0.75)
        #expect(first.value == 0.75)
        #expect(second.value == 0.75)
        #expect(lookups == 1)

        #expect(controller.perform(.interactionEnded) == nil)
        #expect(controller.perform(.rotation(delta: 90, velocity: 0)) == 1)
        #expect(lookups == 2)
    }

    @Test func missingTargetDoesNotFallBackDuringTurn() {
        let slider = Slider(value: 0.5)
        var lookups = 0
        var controller = AdjustUnderCursorActionController {
            lookups += 1
            return lookups == 1 ? nil : slider
        }

        #expect(controller.perform(.rotation(delta: 90, velocity: 0)) == nil)
        #expect(controller.shouldShowHint)
        #expect(controller.perform(.rotation(delta: 90, velocity: 0)) == nil)
        #expect(!controller.shouldShowHint)
        #expect(lookups == 1)
        #expect(slider.values.isEmpty)

        #expect(controller.perform(.interactionEnded) == nil)
        #expect(controller.perform(.rotation(delta: 90, velocity: 0)) == 0.75)
        #expect(lookups == 2)
    }

    @Test func adjustmentsClampAndPressedRotationIsFineGrained() {
        let slider = Slider(value: 0.75)
        var controller = AdjustUnderCursorActionController { slider }

        #expect(controller.perform(.rotation(delta: 360, velocity: 0)) == 1)
        #expect(controller.perform(.pressRotation(delta: -450, velocity: 0)) == 0.75)
        #expect(slider.values == [1, 0.75])
    }

    @Test func failedWriteStopsTheTurnUntilANewLookup() {
        let slider = Slider(value: 0.5, acceptsWrites: false)
        var controller = AdjustUnderCursorActionController { slider }

        #expect(controller.perform(.rotation(delta: 90, velocity: 0)) == nil)
        slider.acceptsWrites = true
        #expect(controller.perform(.rotation(delta: 90, velocity: 0)) == nil)
        #expect(slider.values.isEmpty)
        controller.reset()
        #expect(controller.perform(.rotation(delta: 90, velocity: 0)) == 0.75)
        #expect(slider.values == [0.75])
    }

    private final class Slider: AdjustableSliderTarget {
        let label: String? = "Opacity"
        var value: Double
        var acceptsWrites: Bool
        private(set) var values: [Double] = []

        init(value: Double, acceptsWrites: Bool = true) {
            self.value = value
            self.acceptsWrites = acceptsWrites
        }

        var normalizedValue: Double? { value }

        func setNormalizedValue(_ value: Double) -> Bool {
            guard acceptsWrites else { return false }
            self.value = value
            values.append(value)
            return true
        }
    }
}
