@testable import Dial
import Testing

@MainActor
struct AboutSettingsModelTests {
    @Test func versionDisplayIncludesVersionAndBuild() {
        let model = AboutSettingsModel()

        #expect(model.versionDisplay.contains("Version"))
        #expect(model.versionDisplay.contains("("))
    }
}
