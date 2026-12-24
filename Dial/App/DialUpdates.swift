import Foundation
import Sparkle

@MainActor
enum DialUpdates {
    static let repository = URL(string: "https://github.com/deltaiota/Dial")!
    static let releases = repository.appending(path: "releases")

    static let isConfigured: Bool = {
        #if DEBUG
            false
        #else
            supportsSignedUpdates(Bundle.main.infoDictionary ?? [:])
        #endif
    }()

    static func supportsSignedUpdates(_ info: [String: Any]) -> Bool {
        guard info["CFBundleIdentifier"] as? String == "d.iota.Dial",
              info["SUFeedURL"] as? String == releases.appending(path: "latest/download/appcast.xml").absoluteString,
              info["SUEnableAutomaticChecks"] as? Bool == false,
              info["SUAllowsAutomaticUpdates"] as? Bool == false,
              info["SURequireSignedFeed"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              let key = info["SUPublicEDKey"] as? String,
              Data(base64Encoded: key)?.count == 32
        else { return false }
        return true
    }

    /// Start only on a user request and keep Sparkle alive across settings window closures.
    private static let controller: SPUStandardUpdaterController? = {
        guard isConfigured else { return nil }
        let controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil
        )
        do {
            try controller.updater.start()
            return controller
        } catch {
            return nil
        }
    }()

    static func checkForUpdates(openReleases: (URL) -> Void) {
        guard let controller else {
            openReleases(releases)
            return
        }
        if controller.updater.canCheckForUpdates {
            controller.checkForUpdates(nil)
        }
    }
}
