import AppKit
import KritaAdapterCore
import Luminare
import SwiftUI
import UniformTypeIdentifiers

@main
struct KritaAdapterApp: App {
    var body: some Scene {
        Window("Dial for Krita", id: "setup") {
            KritaSetupView()
                .frame(width: 480, height: 340)
                .onOpenURL(perform: AdapterUpdates.handle)
        }
        .windowResizability(.contentSize)
        .commands { AdapterUpdateCommands() }
    }
}

private struct KritaSetupView: View {
    @State private var status = String(localized: "Not checked")
    @State private var checking = false
    @State private var exportError: String?

    var body: some View {
        LuminareForm {
            LuminareSection("Dial Bridge") {
                Text("In Krita, choose Tools → Scripts → Import Python Plugin, select the ZIP, enable Dial Bridge and restart Krita.")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                Button("Save DialKrita.zip…", action: exportPlugin)
            }
            LuminareSection("Connection") {
                LuminareCompose("Krita") { Text(status).foregroundStyle(.secondary) }
                Button("Test Connection") { Task { await check() } }
                    .disabled(checking)
            }
            Text("In Dial, enable the extension under Adapters, then add the Krita actions under Actions.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .task { await check() }
        .alert("Cannot save Dial Bridge", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button("OK") { exportError = nil }
        } message: { Text(verbatim: exportError ?? "") }
    }

    private func check() async {
        checking = true
        defer { checking = false }
        status = String(localized: "Checking…")
        do {
            let result = try await KritaBridge().status()
            status = result.hasView ? String(localized: "Connected") : String(localized: "Connected · Open a document")
        } catch {
            status = String(localized: "Dial Bridge unavailable: \(error.localizedDescription)")
        }
    }

    private func exportPlugin() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "DialKrita.zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            guard let url = Bundle.main.url(forResource: "DialKrita", withExtension: "zip") else { throw CocoaError(.fileNoSuchFile) }
            try Data(contentsOf: url).write(to: destination, options: .atomic)
        } catch {
            exportError = error.localizedDescription
        }
    }
}
