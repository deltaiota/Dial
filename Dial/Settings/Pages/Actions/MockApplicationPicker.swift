import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MockApplication: Hashable, Identifiable {
    static let allApplications = Self(
        id: "mock.all-applications",
        bundleIdentifier: nil,
        name: "All Applications"
    )

    let id: String
    let bundleIdentifier: String?
    let name: String
}

@MainActor
enum MockApplicationCatalog {
    static func applications(
        actions: [DialAction],
        runningApplications: [NSRunningApplication] = NSWorkspace.shared.runningApplications
    ) -> [MockApplication] {
        var applicationsByBundleIdentifier: [String: MockApplication] = [:]

        for application in runningApplications where application.activationPolicy == .regular {
            guard let bundleIdentifier = application.bundleIdentifier else { continue }
            applicationsByBundleIdentifier[bundleIdentifier] = MockApplication(
                id: bundleIdentifier,
                bundleIdentifier: bundleIdentifier,
                name: application.localizedName ?? displayName(for: bundleIdentifier)
            )
        }

        for bundleIdentifier in actions.flatMap(\.applicationCompatibility.bundleIdentifiers) {
            applicationsByBundleIdentifier[bundleIdentifier] = applicationsByBundleIdentifier[bundleIdentifier]
                ?? MockApplication(
                    id: bundleIdentifier,
                    bundleIdentifier: bundleIdentifier,
                    name: displayName(for: bundleIdentifier)
                )
        }

        return [.allApplications] + applicationsByBundleIdentifier.values.sorted { lhs, rhs in
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }
    }

    private static func displayName(for bundleIdentifier: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return bundleIdentifier
        }
        return Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
    }
}

struct MockApplicationLabel: View {
    let application: MockApplication
    var iconSize: CGFloat = 12

    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(nsImage: icon)
                    .frame(width: iconSize, height: iconSize)
            }
            Text(application.name)
                .lineLimit(1)
        }
    }

    private var icon: NSImage? {
        guard let bundleIdentifier = application.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
        else { return nil }

        let image = NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage
            ?? NSWorkspace.shared.icon(for: .applicationBundle)
        image.size = NSSize(width: iconSize, height: iconSize)
        return image
    }
}
