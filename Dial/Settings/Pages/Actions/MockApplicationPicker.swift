import AppKit
import Combine
import SFSafeSymbols
import SwiftUI
import TranslateKit
import UniformTypeIdentifiers

struct MockApplication: Hashable, Identifiable {
    static let allApplications = Self(
        id: "mock.all-applications",
        bundleIdentifier: nil,
        name: #tk("All Applications")
    )

    let id: String
    let bundleIdentifier: String?
    let name: String
}

@MainActor
enum MockApplicationCatalog {
    static func applications(
        actions: [DialAction],
        selection: String? = nil,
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

        func include(_ identifier: String) {
            guard applicationsByBundleIdentifier[identifier] == nil else { return }
            applicationsByBundleIdentifier[identifier] = MockApplication(
                id: identifier, bundleIdentifier: identifier, name: displayName(for: identifier)
            )
        }
        for action in actions {
            for identifier in action.applicationCompatibility.bundleIdentifiers { include(identifier) }
        }
        if let selection { include(selection) }

        return [.allApplications] + applicationsByBundleIdentifier.values.sorted { lhs, rhs in
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }
    }

    private static func displayName(for bundleIdentifier: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return bundleIdentifier
        }
        let bundle = Bundle(url: url)
        return bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
    }
}

struct MockApplicationPicker: View {
    let actions: [DialAction]
    @Binding var selection: String?
    @State private var applications: [MockApplication] = [.allApplications]
    @State private var icons: [String: NSImage] = [:]

    private var selected: MockApplication {
        applications.first { $0.bundleIdentifier == selection } ?? .allApplications
    }

    var body: some View {
        let center = NSWorkspace.shared.notificationCenter
        let application = selected
        Menu {
            Picker("Preview as", selection: $selection) {
                Text(verbatim: MockApplication.allApplications.name).tag(String?.none)
                if applications.count > 1 {
                    Divider()
                    ForEach(applications.dropFirst()) { item in
                        HStack {
                            if let icon = icons[item.id] { Image(nsImage: icon) }
                            Text(verbatim: item.name)
                        }
                        .tag(item.bundleIdentifier)
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Text("Preview as")
                    .foregroundStyle(.secondary)
                    .fixedSize()
                if let icon = icons[application.id] {
                    Image(nsImage: icon).accessibilityHidden(true)
                }
                Text(verbatim: application.name)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemSymbol: .chevronUpChevronDown)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: 348, minHeight: 32)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .background(.thickMaterial, in: .capsule)
        .overlay { Capsule().strokeBorder(.primary.opacity(0.12)).allowsHitTesting(false) }
        .accessibilityLabel("Preview as")
        .accessibilityValue(Text(verbatim: application.name))
        .help(Text(verbatim: application.name))
        .onChange(of: actions, initial: true) { reload() }
        .onReceive(center.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in reload() }
        .onReceive(center.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in reload() }
    }

    private func reload() {
        let workspace = NSWorkspace.shared
        let running = workspace.runningApplications
        let items = MockApplicationCatalog.applications(actions: actions, selection: selection, runningApplications: running)
        var images: [String: NSImage] = [:]
        var runningIcons: [String: NSImage] = [:]
        for app in running where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, icons[id] == nil else { continue }
            runningIcons[id] = app.icon
        }
        for item in items.dropFirst() {
            if let cached = icons[item.id] {
                images[item.id] = cached
                continue
            }
            let source = runningIcons[item.id]
                ?? workspace.urlForApplication(withBundleIdentifier: item.id).map { workspace.icon(forFile: $0.path) }
                ?? workspace.icon(for: .applicationBundle)
            let image = source.copy() as? NSImage
            image?.size = NSSize(width: 14, height: 14)
            images[item.id] = image
        }
        icons = images
        applications = items
    }
}
