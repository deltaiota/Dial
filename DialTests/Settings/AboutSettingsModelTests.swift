@testable import Dial
import Foundation
import Testing

@MainActor
struct AboutSettingsModelTests {
    @Test func versionDisplayIncludesVersionAndBuild() {
        let model = AboutSettingsModel()

        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        #expect(model.versionDisplay.contains("\(version) (\(build))"))
    }
}
