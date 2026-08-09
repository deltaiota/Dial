@testable import Dial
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
}
