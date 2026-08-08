import AppKit
import Foundation
import Observation
import TranslateKit

@MainActor
@Observable
final class AboutSettingsModel {
    enum UpdateState: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, url: URL)
        case failed
    }

    private struct Release: Decodable {
        let tagName: String
        let htmlURL: URL

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
        }
    }

    private(set) var updateState: UpdateState = .idle
    private(set) var didCopyVersion = false
    var isHoveringHeader = false

    let repositoryURL = URL(string: "https://github.com/deltaiota/Dial")!

    var versionDisplay: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return #tk("Version \(version) (\(build))")
    }

    var headerSubtitle: String {
        isHoveringHeader ? versionDisplay : #tk("Surface Dial support for macOS")
    }

    var versionButtonTitle: String {
        didCopyVersion ? #tk("Copied") : versionDisplay
    }

    var updateButtonTitle: String {
        switch updateState {
        case .idle:
            #tk("Check for Updates…")
        case .checking:
            #tk("Checking…")
        case .upToDate:
            #tk("Up to Date")
        case let .available(version, _):
            #tk("Download \(version)…")
        case .failed:
            #tk("Unable to Check")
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

    func checkForUpdates() async {
        guard updateState != .checking else { return }
        updateState = .checking

        do {
            let endpoint = URL(string: "https://api.github.com/repos/deltaiota/Dial/releases/latest")!
            var request = URLRequest(url: endpoint)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse,
                  response.statusCode == 200
            else {
                throw URLError(.badServerResponse)
            }

            let release = try JSONDecoder().decode(Release.self, from: data)
            let latestVersion = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

            if latestVersion.compare(currentVersion, options: .numeric) == .orderedDescending {
                updateState = .available(version: release.tagName, url: release.htmlURL)
            } else {
                updateState = .upToDate
            }
        } catch {
            updateState = .failed
        }
    }
}
