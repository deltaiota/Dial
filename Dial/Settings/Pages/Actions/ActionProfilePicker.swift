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

    private func selected(_ id: String?) -> Binding<Bool> {
        Binding(get: { selection == id }, set: { if $0 { selection = id } })
    }

    var body: some View {
        LuminareCompose("Profile") {
            Menu {
                Toggle("Global", isOn: selected(nil))
                ForEach(applications) { app in
                    Toggle(isOn: selected(app.id)) {
                        if let icon = icons[app.id] { Image(nsImage: icon) }
                        Text(verbatim: app.name)
                    }
                }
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
                    Spacer(minLength: 6)
                    Image(systemSymbol: .chevronUpChevronDown)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(width: 180)
            }
            .accessibilityLabel("Profile")
            .luminareContentSize(contentMode: .fit, hasFixedHeight: true)
            .luminareRoundingBehavior(top: true, bottom: true)
            .luminareMinHeight(26)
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
