import Foundation
import Sparkle

@MainActor
enum DialUpdates {
    static let repository = URL(string: "https://github.com/deltaiota/Dial")!
    static let releases = repository.appending(path: "releases")
    private static let feed = releases.appending(path: "latest/download/appcast.xml")

    static let isConfigured: Bool = {
        #if DEBUG
            false
        #else
            supportsSignedUpdates(Bundle.main.infoDictionary ?? [:])
        #endif
    }()

    static func supportsSignedUpdates(_ info: [String: Any]) -> Bool {
        guard info["CFBundleIdentifier"] as? String == "d.iota.Dial",
              info["SUFeedURL"] as? String == feed.absoluteString,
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

    private static var feedPublished = false

    private static func isFeedMissing() async -> Bool {
        // GitHub returns 404 until the first stable release has an appcast. Sparkle handles all other errors.
        guard !feedPublished else { return false }
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return false }
        feedPublished = http.statusCode == 200
        return http.statusCode == 404
    }

    static func checkForUpdates(openReleases: (URL) -> Void) async {
        guard let controller, await !isFeedMissing() else {
            openReleases(releases)
            return
        }
        if controller.updater.canCheckForUpdates {
            controller.checkForUpdates(nil)
        }
    }
}
