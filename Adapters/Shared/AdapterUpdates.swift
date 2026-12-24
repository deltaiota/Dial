import AppKit
import Foundation
import Sparkle
import SwiftUI

@MainActor
enum AdapterUpdates {
    private struct Configuration {
        let feed: URL
        let request: URL
        let sandboxed: Bool
    }

    private static let repository = URL(string: "https://github.com/deltaiota/Dial")!
    private static let releases = repository.appending(path: "releases")

    private static let configuration: Configuration? = {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        let slug: String
        let requestScheme: String
        let sandboxed: Bool
        switch bundleID {
        case "d.iota.Dial.CommonAdapter":
            slug = "phonebook"
            requestScheme = "dial-phonebook"
            sandboxed = true
        case "d.iota.Dial.KritaAdapter":
            slug = "krita"
            requestScheme = "dial-krita"
            sandboxed = false
        case "d.iota.Dial.ResolveAdapter":
            slug = "resolve"
            requestScheme = "dial-resolve"
            sandboxed = false
        default:
            return nil
        }
        return Configuration(
            feed: releases.appending(path: "download/feeds/\(slug).xml"),
            request: URL(string: "\(requestScheme)://check-for-updates")!,
            sandboxed: sandboxed
        )
    }()

    private static let controller: SPUStandardUpdaterController? = {
        guard let configuration, supportsSignedUpdates(Bundle.main.infoDictionary ?? [:], configuration) else {
            return nil
        }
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

    static func handle(_ url: URL) {
        guard url == configuration?.request else { return }
        checkForUpdates()
    }

    static func checkForUpdates() {
        Task {
            guard let controller, let configuration, await !isFeedMissing(configuration.feed) else {
                NSWorkspace.shared.open(releases)
                return
            }
            if controller.updater.canCheckForUpdates {
                controller.checkForUpdates(nil)
            }
        }
    }

    private static func supportsSignedUpdates(_ info: [String: Any], _ configuration: Configuration) -> Bool {
        guard info["SUFeedURL"] as? String == configuration.feed.absoluteString,
              info["SUEnableAutomaticChecks"] as? Bool == false,
              info["SUAllowsAutomaticUpdates"] as? Bool == false,
              info["SURequireSignedFeed"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              let key = info["SUPublicEDKey"] as? String,
              Data(base64Encoded: key)?.count == 32
        else { return false }
        return !configuration.sandboxed || info["SUEnableInstallerLauncherService"] as? Bool == true
    }

    private static func isFeedMissing(_ feed: URL) async -> Bool {
        // Dedicated feeds do not exist before their first stable release. Keep pre-release builds useful without
        // asking Sparkle to consume an unsigned or unrelated feed.
        guard !feedPublished else { return false }
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return false }
        feedPublished = http.statusCode == 200
        return http.statusCode == 404
    }
}

struct AdapterUpdateCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") {
                AdapterUpdates.checkForUpdates()
            }
        }
    }
}
