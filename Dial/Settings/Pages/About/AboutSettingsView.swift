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
                Image(systemName: "dial.medium")
                    .font(.system(size: 44, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 60, height: 60)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Dial")
                        .font(.title2.weight(.semibold))
                    Text("Surface Dial support for macOS")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    model.copyVersion()
                } label: {
                    Label(
                        model.versionButtonTitle,
                        systemImage: model.didCopyVersion ? "checkmark" : "document.on.clipboard"
                    )
                    .contentTransition(.symbolEffect(.replace))
                }
                .luminareRoundingBehavior(top: true, bottom: true)
                .animation(animation, value: model.didCopyVersion)
            }
            .padding(12)
        }
    }

    private var updateSection: some View {
        LuminareSection("Updates") {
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
        LuminareSection("Community") {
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
            creditRow("NNN-Studio Dial", detail: "Original Dial interface", url: "https://github.com/NNN-Studio/Dial")
            creditRow("MacDial", detail: "Original macOS device support", url: "https://github.com/andreasjhkarlsson/mac-dial")
            creditRow("Luminare", detail: "Settings design system", url: "https://github.com/MrKai77/Luminare")
            creditRow("TranslateKit", detail: "Localization support", url: "https://github.com/FlineDev/TranslateKit")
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
