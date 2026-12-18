import AppKit
import Luminare
import SFSafeSymbols
import SwiftUI

struct ActionProfilePicker: View {
    @Binding var selection: String?
    let router: ActionRouter
    @State private var confirmingRemoval = false
    @State private var applications: [MockApplication] = []
    @State private var icons: [String: NSImage] = [:]

    var body: some View {
        LuminareCompose("Profile") {
            Menu {
                Picker("", selection: $selection) {
                    Text("Global").tag(String?.none)
                    ForEach(applications) { app in
                        HStack {
                            if let icon = icons[app.id] { Image(nsImage: icon) }
                            Text(verbatim: app.name)
                        }
                        .tag(app.bundleIdentifier)
                    }
                }
                .pickerStyle(.inline)
                Divider()
                Button("Add Application…") {
                    Task { @MainActor in
                        guard let id = await ActionApplicationSelection.choose(multiple: false).first else { return }
                        if router.profiles.applications[id] == nil {
                            router.updateProfile(router.profiles.global, for: id)
                        }
                        selection = id
                    }
                }
                if selection != nil {
                    Button("Remove Profile…", role: .destructive) { confirmingRemoval = true }
                }
            } label: {
                HStack(spacing: 6) {
                    if let selection {
                        if let icon = icons[selection] { Image(nsImage: icon) }
                        Text(verbatim: applications.first { $0.id == selection }?.name ?? selection)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("Global")
                    }
                    Image(systemSymbol: .chevronUpChevronDown)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityLabel("Profile")
            .luminareContentSize(contentMode: .fit, hasFixedHeight: true)
            .luminareRoundingBehavior(top: true, bottom: true)
            .luminareMinHeight(26)
            .frame(maxWidth: 200, alignment: .trailing)
        }
        .onChange(of: Set(router.profiles.applications.keys), initial: true) { _, identifiers in
            applications = MockApplicationCatalog.applications(
                actions: [], profileIDs: identifiers, runningApplications: []
            ).filter { $0.bundleIdentifier != nil }
            icons = identifiers.reduce(into: [:]) { result, identifier in
                result[identifier] = MockApplicationCatalog.icon(for: identifier)
            }
        }
        .alert("Remove Profile?", isPresented: $confirmingRemoval) {
            Button("Remove", role: .destructive) {
                guard let id = selection else { return }
                selection = nil
                router.removeProfile(for: id)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This application will use the global actions and settings again.")
        }
    }
}
