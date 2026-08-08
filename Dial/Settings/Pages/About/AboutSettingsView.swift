import AppKit
import Luminare
import SwiftUI

struct AboutSettingsView: View {
    @State private var model = AboutSettingsModel()

    @Environment(\.luminareAnimation) private var animation
    @Environment(\.openURL) private var openURL

    var body: some View {
        LuminareForm {
            headerSection
            updateSection
            communitySection
            creditsSection
        }
    }

    private var headerSection: some View {
        LuminareSection {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 60, height: 60)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Dial")
                        .fontWeight(.medium)
                    Group {
                        if model.isHoveringHeader {
                            Text(model.versionDisplay)
                        } else {
                            Text("Surface Dial support for macOS")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                }

                Spacer()

                if model.isHoveringHeader {
                    Button {
                        model.copyVersion()
                    } label: {
                        Image(systemName: model.didCopyVersion ? "checkmark" : "document.on.clipboard")
                            .padding(4)
                            .contentShape(.rect)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .luminareContentSize(
                        aspectRatio: 1,
                        contentMode: .fit,
                        hasFixedHeight: true
                    )
                    .luminareRoundingBehavior(top: true, bottom: true)
                    .luminareSurfaceStyle(.flat)
                }
            }
            .padding(.trailing, 8)
            .padding(4)
            .onHover { model.isHoveringHeader = $0 }
            .animation(animation, value: model.isHoveringHeader)
            .animation(animation, value: model.didCopyVersion)
        }
    }

    private var updateSection: some View {
        LuminareSection {
            LuminareButtonRow {
                Button(model.updateButtonTitle) {
                    if case let .available(_, url) = model.updateState {
                        openURL(url)
                    } else {
                        Task { await model.checkForUpdates() }
                    }
                }
                .disabled(model.updateState == .checking)
            }
        }
    }

    private var communitySection: some View {
        LuminareSection {
            Text("Report problems, suggest integrations, or contribute improvements on GitHub.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(8)

            LuminareButtonRow {
                Button("Open GitHub") {
                    openURL(model.repositoryURL)
                }
                Button("Report an Issue") {
                    openURL(model.repositoryURL.appending(path: "issues/new"))
                }
            }
        }
    }

    private var creditsSection: some View {
        LuminareSection("Acknowledgements") {
            creditRow("Luminare", detail: "Settings design system", url: "https://github.com/MrKai77/Luminare")
        }
    }

    private func creditRow(
        _ name: LocalizedStringKey,
        detail: LocalizedStringKey,
        url: String
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                if let url = URL(string: url) {
                    openURL(url)
                }
            } label: {
                Image(systemName: "link")
            }
            .luminareContentSize(
                aspectRatio: 1,
                contentMode: .fit,
                hasFixedHeight: true
            )
            .luminareSurfaceStyle(.flat)
        }
        .padding(12)
    }
}
