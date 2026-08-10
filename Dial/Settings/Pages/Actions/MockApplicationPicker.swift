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
            Image(nsImage: icon)
                .frame(width: iconSize, height: iconSize)
            Text(application.name)
                .lineLimit(1)
        }
    }

    private var icon: NSImage {
        if let bundleIdentifier = application.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            let image = NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage
                ?? NSWorkspace.shared.icon(for: .applicationBundle)
            image.size = NSSize(width: iconSize, height: iconSize)
            return image
        }
        return allApplicationsIcon
    }

    private var allApplicationsIcon: NSImage {
        let size = NSSize(width: iconSize, height: iconSize)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.setFill()
            let gap: CGFloat = 2
            let cellSize = (rect.width - gap) / 2
            for x in [rect.minX, rect.minX + cellSize + gap] {
                for y in [rect.minY, rect.minY + cellSize + gap] {
                    NSBezierPath(
                        roundedRect: NSRect(x: x, y: y, width: cellSize, height: cellSize),
                        xRadius: 1,
                        yRadius: 1
                    ).fill()
                }
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
