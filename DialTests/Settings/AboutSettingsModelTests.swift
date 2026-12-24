@testable import Dial
import Foundation
import Testing

@MainActor
struct AboutSettingsModelTests {
    #if DEBUG
        @Test func debugBuildOpensDialReleasesWithoutStartingAnUpdater() async {
            var opened: [URL] = []
            await DialUpdates.checkForUpdates { opened.append($0) }
            #expect(opened.map(\.absoluteString) == ["https://github.com/deltaiota/Dial/releases"])
        }
    #endif

    @Test func signedUpdatesRequireDialFeedAndKey() {
        let configuration: [String: Any] = [
            "CFBundleIdentifier": "d.iota.Dial",
            "SUFeedURL": "https://github.com/deltaiota/Dial/releases/latest/download/appcast.xml",
            "SUPublicEDKey": Data(0 ..< 32).base64EncodedString(),
            "SUEnableAutomaticChecks": false,
            "SUAllowsAutomaticUpdates": false,
            "SUVerifyUpdateBeforeExtraction": true,
            "SURequireSignedFeed": true
        ]
        #expect(DialUpdates.supportsSignedUpdates(configuration))
        for field in configuration.keys {
            var incomplete = configuration
            incomplete[field] = nil
            #expect(!DialUpdates.supportsSignedUpdates(incomplete))
        }
        for invalid in [
            ["SUFeedURL": "https://github.com/deltaiota/Other/releases/latest/download/appcast.xml"],
            ["SUFeedURL": "http://github.com/deltaiota/Dial/releases/latest/download/appcast.xml"],
            ["SUPublicEDKey": "invalid"],
            ["SUPublicEDKey": Data(0 ..< 31).base64EncodedString()]
        ] {
            let info = configuration.merging(invalid) { _, replacement in replacement }
            #expect(!DialUpdates.supportsSignedUpdates(info))
        }
    }

    @Test func versionDisplayIncludesVersionAndBuild() {
        let model = AboutSettingsModel()

        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        #expect(model.versionDisplay.contains("\(version) (\(build))"))
    }
}
