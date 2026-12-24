import AppKit
import Luminare
import SwiftUI
import UniformTypeIdentifiers

struct AdapterSetupView: View {
    let entry: AdapterCatalog.Entry
    let item: AdapterListItem
    @Binding var isInstalling: Bool
    let installed: () -> Void
    @State private var failure: AdapterInstallation.Failure?
    @State private var openFailed = false
    @State private var choosingFile = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if item.client == nil, item.container == nil {
                switch entry.compatibility() {
                case .newerSystem:
                    Text("This adapter requires macOS \(entry.minimumMacOS) or later.")
                case .newerDial:
                    Text("Update Dial before installing this adapter.")
                case .olderProtocol:
                    Text("This adapter needs an update to work with this version of Dial.")
                case .supported:
                    if entry.release == nil {
                        Text("No public download yet. You can install a signed copy of the adapter app.")
                    } else {
                        Text("Unzip the download, then select the adapter app to install it in ~/Applications.")
                    }
                    LuminareSection {
                        if let url = entry.downloadURL {
                            Link("Download", destination: url)
                                .luminareRoundingBehavior(top: true, bottom: false)
                        }
                        Button { choosingFile = true } label: {
                            if isInstalling {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("Install from File…")
                            }
                        }
                        .disabled(isInstalling)
                        .luminareRoundingBehavior(top: entry.downloadURL == nil, bottom: true)
                    }
                    if let failure { errorText(failure).foregroundStyle(.red) }
                }
            } else {
                if item.updateAvailable, let url = entry.downloadURL, let release = entry.release {
                    LuminareSection {
                        Link("Download Version \(release.version)", destination: url)
                            .luminareRoundingBehavior(top: true, bottom: true)
                    }
                }
                if item.client == nil {
                    Text("Open the adapter app once, then enable it in Manage Adapters.")
                }
                switch entry.bridge {
                case .krita:
                    Text(
                        "Import DialKrita.zip in Krita and enable Dial Bridge. Test the connection in the adapter app."
                    )
                case .resolve:
                    Text("Start the bridge in the adapter app and leave it open while using Resolve.")
                case nil:
                    EmptyView()
                }
                if let container = item.container {
                    LuminareSection {
                        Button("Open Adapter App") {
                            Task {
                                do {
                                    _ = try await NSWorkspace.shared.openApplication(
                                        at: container.url, configuration: .init()
                                    )
                                    openFailed = false
                                } catch {
                                    openFailed = true
                                }
                            }
                        }
                        .luminareRoundingBehavior(top: true, bottom: false)
                        Button("Check for Updates…") {
                            checkForUpdates(in: container)
                        }
                        .luminareRoundingBehavior(top: false, bottom: true)
                    }
                    if openFailed { Text("Couldn’t open the adapter app.").foregroundStyle(.red) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.application]) { result in
            switch result {
            case let .success(url): Task { await install(url) }
            case .failure: failure = .copyFailed
            }
        }
        .fileDialogDefaultDirectory(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first)
        .fileDialogMessage(Text("Choose \(entry.id.containerName).app to install in ~/Applications."))
        .fileDialogConfirmationLabel(Text("Install"))
    }

    private func checkForUpdates(in container: AdapterContainer) {
        guard let request = updateRequest else {
            openFailed = true
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(
            [request], withApplicationAt: container.url, configuration: configuration
        ) { _, error in
            Task { @MainActor in openFailed = error != nil }
        }
    }

    private var updateRequest: URL? {
        URL(string: "dial-\(entry.id.slug)://check-for-updates")
    }

    private func install(_ url: URL) async {
        guard !isInstalling else { return }
        failure = nil
        isInstalling = true
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
            isInstalling = false
        }
        do {
            guard AdapterContainer.locate(entry.id) == nil else { throw AdapterInstallation.Failure.alreadyInstalled }
            _ = try await AdapterInstallation.install(
                url, bundleID: entry.id.rawValue, extensionID: entry.id.extensionID
            )
            installed()
        } catch {
            failure = error as? AdapterInstallation.Failure ?? .copyFailed
        }
    }

    private func errorText(_ failure: AdapterInstallation.Failure) -> Text {
        switch failure {
        case .wrongApp: Text("Choose the matching adapter app with its Dial extension.")
        case .invalidSignature: Text("The adapter and its extension must be signed by Dial’s developer.")
        case .alreadyInstalled: Text("An app already exists at this location. Nothing was replaced.")
        case .copyFailed: Text("Couldn’t copy the adapter to ~/Applications.")
        }
    }
}
