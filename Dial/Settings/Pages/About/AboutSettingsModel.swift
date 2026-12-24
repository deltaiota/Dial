import AppKit
import Foundation
import Observation
import TranslateKit

@MainActor
@Observable
final class AboutSettingsModel {
    private(set) var didCopyVersion = false
    var isHoveringHeader = false

    let repositoryURL = DialUpdates.repository

    var versionDisplay: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return #tk("Version \(version) (\(build))")
    }

    var headerSubtitle: String {
        isHoveringHeader ? versionDisplay : #tk("Surface Dial support for macOS.")
    }

    var versionButtonTitle: String {
        didCopyVersion ? #tk("Copied") : versionDisplay
    }

    var updateButtonTitle: String {
        if DialUpdates.isConfigured {
            #tk("Check for Updates…")
        } else {
            #tk("View Releases…")
        }
    }

    func copyVersion() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(versionDisplay, forType: .string)
        didCopyVersion = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            self?.didCopyVersion = false
        }
    }
}
