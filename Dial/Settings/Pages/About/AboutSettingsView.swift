import AppKit
import Luminare
import SFSafeSymbols
import SwiftUI

struct AboutSettingsView: View {
    @State private var model = AboutSettingsModel()
    @State private var checkingForUpdates = false

    @Environment(\.luminareAnimation) private var animation
    @Environment(\.openURL) private var openURL

    var body: some View {
        LuminareForm {
            headerSection
            updateSection
            communitySection
            creditsSection
            #if DEBUG
                debugSection
            #endif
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
                    Text(model.headerSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(
                            .numericText(countsDown: !model.isHoveringHeader)
                        )
                }

                Spacer()

                if model.isHoveringHeader {
                    Button {
                        model.copyVersion()
                    } label: {
                        Image(systemSymbol: model.didCopyVersion ? .checkmark : .documentOnClipboard)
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
            .luminareRoundingBehavior(top: true, bottom: true)
        }
    }

    private var updateSection: some View {
        LuminareSection {
            LuminareButtonRow {
                Button(model.updateButtonTitle) {
                    checkingForUpdates = true
                    Task {
                        await DialUpdates.checkForUpdates { openURL($0) }
                        checkingForUpdates = false
                    }
                }
                .disabled(checkingForUpdates)
            }
            .luminareRoundingBehavior(top: true, bottom: true)
        }
    }

    private var communitySection: some View {
        LuminareSection {
            Text("Report problems, suggest integrations, or contribute improvements on GitHub.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(8)
                .luminareRoundingBehavior(top: true)

            LuminareButtonRow {
                Button("Open GitHub") {
                    openURL(model.repositoryURL)
                }
                Button("Report an Issue") {
                    openURL(model.repositoryURL.appending(path: "issues/new"))
                }
            }
            .luminareRoundingBehavior(bottom: true)
        }
    }

    #if DEBUG
        @State private var previewSpace = false
        private var debugSection: some View {
            @Bindable var device = SurfaceDialDevice.shared
            return LuminareSection("Debug") {
                LuminareToggle("Use Dial Simulator", isOn: $device.useSimulator)
                    .luminareRoundingBehavior(top: true)
                LuminareToggle(isOn: Binding(
                    get: { ActionRouter.shared.isTestingHUD },
                    set: { DialController.shared.setHUDTesting($0) }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Use Debug Actions")
                        Text("Temporarily replaces your actions. No commands are sent.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                LuminareButtonRow {
                    Button("Dial Input Inspector") {
                        DialInputInspectorController.shared.show()
                    }
                    Button("Spatial Preview") { previewSpace = true }
                }
                .luminareRoundingBehavior(bottom: true)
            }
            .sheet(isPresented: $previewSpace) { SpatialPreview(selection: ActionRouter.shared.selection) }
        }
    #endif

    private var creditsSection: some View {
        LuminareSection("Acknowledgements") {
            creditRow("Luminare", detail: "Settings design system", url: "https://github.com/MrKai77/Luminare")
                .luminareRoundingBehavior(top: true, bottom: true)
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
                Image(systemSymbol: .link)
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
