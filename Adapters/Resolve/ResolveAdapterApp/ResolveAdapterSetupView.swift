import AppKit
import Luminare
import ResolveAdapterCore
import SwiftUI

struct ResolveAdapterSetupView: View {
    @State private var model = ResolveAdapterSetupModel()

    private let resolveURL = URL(filePath: "/Applications/DaVinci Resolve/DaVinci Resolve.app", directoryHint: .isDirectory)
    private let scriptingURL = URL(filePath: "/Library/Application Support/Blackmagic Design/DaVinci Resolve/Developer/Scripting", directoryHint: .isDirectory)

    var body: some View {
        LuminareForm {
            LuminareSection {
                VStack(spacing: 12) {
                    Image(systemName: "film.stack.fill")
                        .font(.system(size: 52, weight: .medium))
                        .foregroundStyle(.tint)
                    Text("Dial Resolve Adapter")
                        .font(.title.bold())
                    Text("Frame-accurate timeline control for DaVinci Resolve")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }

            LuminareSection("Installation") {
                statusRow(
                    "DaVinci Resolve",
                    isAvailable: FileManager.default.fileExists(atPath: resolveURL.path)
                )
                statusRow(
                    "Resolve scripting API",
                    isAvailable: FileManager.default.fileExists(atPath: scriptingURL.path)
                )
            }

            LuminareSection("Connection") {
                connectionStatus
                LuminareButtonRow {
                    Button("Test connection") {
                        Task { await model.probe() }
                    }
                    .disabled(model.status == .checking)

                    Button("Open DaVinci Resolve") {
                        NSWorkspace.shared.open(resolveURL)
                    }
                    .disabled(!FileManager.default.fileExists(atPath: resolveURL.path))
                }
            }
        }
        .padding(20)
        .task {
            await model.probe()
        }
    }

    @ViewBuilder
    private var connectionStatus: some View {
        switch model.status {
        case .idle:
            Label("Not checked", systemImage: "circle.dotted")
        case .checking:
            Label("Checking Resolve…", systemImage: "progress.indicator")
        case let .available(state):
            HStack {
                Label("Connected", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Text("\(state.page.capitalized) · \(state.timecode)")
                    .fontDesign(.monospaced)
            }
        case let .unavailable(message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    private func statusRow(_ name: String, isAvailable: Bool) -> some View {
        HStack {
            Label(
                name,
                systemImage: isAvailable ? "checkmark.circle.fill" : "xmark.circle.fill"
            )
            Spacer()
            Text(isAvailable ? "Available" : "Missing")
                .foregroundStyle(isAvailable ? .green : .red)
        }
    }
}
