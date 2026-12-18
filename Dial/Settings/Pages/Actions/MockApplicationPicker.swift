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
        profileIDs: Set<String> = [],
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
        for identifier in profileIDs { include(identifier) }
        for action in actions {
            for identifier in action.applicationCompatibility.bundleIdentifiers { include(identifier) }
        }
        if let selection { include(selection) }

        return [.allApplications] + applicationsByBundleIdentifier.values.sorted { lhs, rhs in
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }
    }

    static func icon(for identifier: String, runningIcon: NSImage? = nil) -> NSImage? {
        let workspace = NSWorkspace.shared
        let source = runningIcon
            ?? workspace.urlForApplication(withBundleIdentifier: identifier).map { workspace.icon(forFile: $0.path) }
            ?? workspace.icon(for: .applicationBundle)
        let image = source.copy() as? NSImage
        image?.size = NSSize(width: 14, height: 14)
        return image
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
    let profileIDs: Set<String>
    @Binding var selection: String?
    @State private var applications: [MockApplication] = [.allApplications]
    @State private var icons: [String: NSImage] = [:]

    private var selected: MockApplication {
        applications.first { $0.bundleIdentifier == selection } ?? .allApplications
    }

    var body: some View {
        let center = NSWorkspace.shared.notificationCenter
        let application = selected
        HStack(spacing: 8) {
            Text("Preview as")
                .foregroundStyle(.secondary)
                .fixedSize()
            if let icon = icons[application.id] {
                Image(nsImage: icon)
            }
            Text(verbatim: application.name)
                .fontWeight(.medium)
                .lineLimit(1)
                .truncationMode(.middle)
            Image(systemSymbol: .chevronUpChevronDown)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 348, minHeight: 32)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 14)
        .background {
            if #available(macOS 26, *) {
                Capsule().fill(.clear).glassEffect(.regular.interactive(), in: .capsule)
            } else {
                Capsule().fill(.thickMaterial)
            }
        }
        .accessibilityHidden(true)
        .overlay {
            ApplicationPopUp(applications: applications, icons: icons, selection: $selection)
                .accessibilityLabel("Preview as")
                .accessibilityValue(Text(verbatim: application.name))
        }
        .help(Text(verbatim: application.name))
        .onChange(of: actions, initial: true) { reload() }
        .onChange(of: profileIDs) { reload() }
        .onReceive(center.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in reload() }
        .onReceive(center.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in reload() }
    }

    private func reload() {
        let workspace = NSWorkspace.shared
        let running = workspace.runningApplications
        let items = MockApplicationCatalog.applications(
            actions: actions, profileIDs: profileIDs, selection: selection, runningApplications: running
        )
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
            images[item.id] = MockApplicationCatalog.icon(for: item.id, runningIcon: runningIcons[item.id])
        }
        icons = images
        applications = items
    }
}

private struct ApplicationPopUp: NSViewRepresentable {
    let applications: [MockApplication]
    let icons: [String: NSImage]
    @Binding var selection: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.isTransparent = true
        button.preferredEdge = .maxY
        button.autoenablesItems = false
        button.menu?.delegate = context.coordinator
        button.addItem(withTitle: "")
        return button
    }

    func updateNSView(_: NSPopUpButton, context: Context) {
        context.coordinator.picker = self
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: NSPopUpButton, context _: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    @MainActor
    final class Coordinator: NSObject, NSMenuDelegate {
        var picker: ApplicationPopUp

        init(_ picker: ApplicationPopUp) { self.picker = picker }

        func menuNeedsUpdate(_ menu: NSMenu) {
            // The first item is the pull-down button's title, not a choice.
            while menu.numberOfItems > 1 { menu.removeItem(at: menu.numberOfItems - 1) }
            for (index, app) in picker.applications.enumerated() {
                if index == 1 { menu.addItem(.separator()) }
                let item = menu.addItem(withTitle: app.name, action: #selector(select(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = app.bundleIdentifier
                item.image = picker.icons[app.id]
                #if compiler(>=6.4)
                    if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
                #endif
                item.state = app.bundleIdentifier == picker.selection ? .on : .off
            }
        }

        @objc private func select(_ sender: NSMenuItem) {
            picker.selection = sender.representedObject as? String
        }
    }
}
