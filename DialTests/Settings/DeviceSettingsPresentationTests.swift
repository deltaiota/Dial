@testable import Dial
import Foundation
import Testing

struct DeviceSettingsPresentationTests {
    @Test func disconnectedArtworkIsDimmed() {
        #expect(DeviceSettingsPresentation.artworkOpacity(isConnected: false) == 0.35)
        #expect(DeviceSettingsPresentation.artworkSaturation(isConnected: false) == 0.15)
    }

    @Test func connectedArtworkUsesFullEmphasis() {
        #expect(DeviceSettingsPresentation.artworkOpacity(isConnected: true) == 1)
        #expect(DeviceSettingsPresentation.artworkSaturation(isConnected: true) == 1)
    }

    @Test func hapticTestRequiresConnectionAndEnabledFeedback() {
        #expect(DeviceSettingsPresentation.canTestHaptic(isConnected: true, hapticsEnabled: true))
        #expect(!DeviceSettingsPresentation.canTestHaptic(isConnected: false, hapticsEnabled: true))
        #expect(!DeviceSettingsPresentation.canTestHaptic(isConnected: true, hapticsEnabled: false))
    }

    @Test func mapsButtonAndRotationStates() {
        let pressedClockwise = SurfaceDialReport(
            buttonState: .pressed,
            rotationDelta: 2,
            timestamp: 1,
            bytes: Data()
        )
        let releasedCounterclockwise = SurfaceDialReport(
            buttonState: .released,
            rotationDelta: -1,
            timestamp: 2,
            bytes: Data()
        )

        #expect(DeviceSettingsPresentation.isPressed(pressedClockwise))
        #expect(!DeviceSettingsPresentation.isPressed(releasedCounterclockwise))
        #expect(DeviceSettingsPresentation.rotationDirection(2) == .clockwise)
        #expect(DeviceSettingsPresentation.rotationDirection(-1) == .counterclockwise)
        #expect(DeviceSettingsPresentation.rotationDirection(0) == .none)
    }
}
