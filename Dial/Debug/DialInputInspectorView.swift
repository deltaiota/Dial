#if DEBUG
    import AppKit
    import DialAdapterKit
    import Luminare
    import Observation
    import SFSafeSymbols
    import SwiftUI
    import UniformTypeIdentifiers

    struct DialInputInspectorView: View {
        @Bindable var model: DialInputInspectorModel

        var body: some View {
            VStack(spacing: 0) {
                header
                Divider()
                playbackControls
                Divider()
                if model.showsActionHUD {
                    ActionHUDGallery(model: model)
                } else {
                    HSplitView {
                        rawReportPane
                            .frame(minWidth: 400)
                        actionPane
                            .frame(minWidth: 400)
                    }
                }
            }
            .background(.ultraThinMaterial)
            .alert("Input recording", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: model.errorMessage ?? "")
            }
        }

        private var header: some View {
            HStack(spacing: 12) {
                LuminareCompactPicker(selection: $model.showsActionHUD) {
                    ForEach([false, true], id: \.self) { gallery in
                        let title: LocalizedStringKey = gallery ? "Action HUD" : "Reports"
                        Text(title)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(.rect)
                    }
                }
                .luminareCompactPickerStyle(.segmented)
                .luminareToolbarControls()
                .frame(width: 212, height: 36)
                Spacer()
                status(
                    "Button",
                    value: model.physicalButtonIsPressed ? "Pressed" : "Released",
                    active: model.physicalButtonIsPressed
                )
                status(
                    "Recognized press",
                    value: model.recognizedPressIsActive ? "Active" : "Inactive",
                    active: model.recognizedPressIsActive
                )
                Spacer()
                Button("Clear", systemSymbol: .trash) { model.clear() }
                    .buttonStyle(.luminareToolbarText)
                    .fixedSize()
                    .disabled(model.isBusy)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }

        private var playbackControls: some View {
            HStack(spacing: 10) {
                if model.isBusy {
                    Button("Stop", systemSymbol: .stopFill) { model.stop() }
                        .keyboardShortcut(.escape, modifiers: [])
                    if model.isRecording {
                        Text("Recording · \(model.recording.frames.count) reports")
                            .foregroundStyle(.red)
                    } else if model.countdown > 0 {
                        Text("Switch to the target app. Running actions in \(model.countdown)…")
                    } else {
                        Text("Replaying input…")
                    }
                    Spacer()
                } else {
                    Button("Record", systemSymbol: .recordCircle) { model.startRecording() }
                    LuminareCompactPicker(selection: $model.selectedSample) {
                        if !model.recording.frames.isEmpty {
                            Text("Recording · \(model.recording.frames.count) reports")
                                .tag(nil as DialInputTrace.Sample?)
                            Divider()
                        }
                        ForEach(DialInputTrace.Sample.allCases, id: \.self) { sample in
                            Text(sample.title).tag(Optional(sample))
                        }
                    }
                    .luminareCompactPickerStyle(.menu)
                    .accessibilityLabel("Input")
                    .frame(width: 260)
                    LuminareToolbarButtonGroup {
                        Button("Open…", systemSymbol: .folder, action: openTrace)
                            .help("Open…")
                            .keyboardShortcut("o")
                        Button("Save…", systemSymbol: .squareAndArrowDown, action: saveTrace)
                            .help("Save…")
                            .keyboardShortcut("s")
                    }
                    .labelStyle(.iconOnly)
                    Spacer()
                    Button("Replay", systemSymbol: .playFill) { model.play() }
                        .keyboardShortcut(.return, modifiers: [])
                    Button("Run Actions in 3s") { model.play(runActions: true) }
                        .help("Replay the physical input through action switching, holds, and the action menu in the frontmost app.")
                }
            }
            .buttonStyle(.luminareToolbarText)
            .frame(height: 36)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }

        private func openTrace() {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            model.load(url)
        }

        private func saveTrace() {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "Dial.json"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                try model.selectedTrace.save(url)
            } catch {
                model.errorMessage = error.localizedDescription
            }
        }

        private var rawReportPane: some View {
            inspectorPane(
                title: "Raw HID reports",
                subtitle: "Newest first",
                count: model.rawReports.count
            ) {
                if model.rawReports.isEmpty {
                    emptyState("Rotate or press the Surface Dial", systemImage: .hockeyPuck)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(model.rawReports.reversed()) { report in
                                rawReportRow(report)
                                Divider()
                            }
                        }
                    }
                }
            }
        }

        private var actionPane: some View {
            inspectorPane(
                title: "Interaction reporter",
                subtitle: "Adjacent categories · newest first",
                count: model.actions.count
            ) {
                if model.actionGroups.isEmpty {
                    emptyState("Recognized interactions appear here", systemImage: .boltHorizontalCircle)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(model.actionGroups.reversed()) { group in
                                actionGroup(group)
                                Divider()
                            }
                        }
                    }
                }
            }
        }

        private func inspectorPane(
            title: LocalizedStringKey,
            subtitle: LocalizedStringKey,
            count: Int,
            @ViewBuilder content: () -> some View
        ) -> some View {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.headline)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(count.formatted())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                Divider()
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }

        private func rawReportRow(_ report: DialInputInspectorModel.RawReportEntry) -> some View {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("#\(report.id.formatted())")
                        .foregroundStyle(.secondary)
                    Text(report.buttonState == .pressed ? LocalizedStringKey("PRESSED") : LocalizedStringKey("RELEASED"))
                        .foregroundStyle(report.buttonState == .pressed ? .orange : .secondary)
                    Spacer()
                    Text("Δ \(report.rotationDelta, format: .number.sign(strategy: .always()).precision(.fractionLength(0 ... 1)))°")
                        .foregroundStyle(report.rotationDelta == 0 ? Color.secondary : Color.cyan)
                }
                Text(report.bytes)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                Text("HID timestamp \(report.hidTimestamp.formatted())")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .font(.caption.monospaced())
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }

        @ViewBuilder
        private func actionGroup(_ group: DialInputInspectorModel.ActionGroup) -> some View {
            if group.entries.count == 1 {
                actionRow(group.latest)
            } else {
                VStack(spacing: 0) {
                    Button {
                        model.toggleActionGroup(group.id)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemSymbol: group.latest.systemImage)
                                .font(.body)
                                .foregroundStyle(color(for: group.category))
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.category.title)
                                Text(group.summary)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text(group.entries.count.formatted())
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Image(systemSymbol: .chevronRight)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(model.isActionGroupExpanded(group.id) ? 90 : 0))
                        }
                        .contentShape(.rect)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)

                    if model.isActionGroupExpanded(group.id) {
                        ForEach(group.entries.reversed()) { action in
                            Divider()
                                .padding(.leading, 46)
                            actionRow(action, isNested: true)
                        }
                    }
                }
            }
        }

        private func actionRow(
            _ action: DialInputInspectorModel.ActionEntry,
            isNested: Bool = false
        ) -> some View {
            HStack(spacing: 10) {
                Image(systemSymbol: action.systemImage)
                    .font(.body)
                    .foregroundStyle(color(for: action.category))
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(action.title)
                    Text(action.detail)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()
                Text("#\(action.id.formatted())")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.leading, isNested ? 34 : 12)
            .padding(.trailing, 12)
            .padding(.vertical, 9)
            .background(isNested ? Color.primary.opacity(0.025) : Color.clear)
        }

        private func emptyState(_ title: LocalizedStringKey, systemImage: SFSymbol) -> some View {
            ContentUnavailableView(title, systemImage: systemImage.rawValue)
        }

        private func status(_ title: LocalizedStringKey, value: LocalizedStringKey, active: Bool) -> some View {
            HStack(spacing: 7) {
                Circle()
                    .fill(active ? Color.orange : Color.secondary.opacity(0.35))
                    .frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.caption.monospacedDigit().weight(.medium))
                }
            }
        }

        private func color(for category: DialInputInspectorModel.ActionCategory) -> Color {
            switch category {
            case .rotation, .pressedRotation: .cyan
            case .actionSelection: .green
            case .hold: .orange
            case .menu: .purple
            case .lifecycle: .secondary
            }
        }
    }
#endif
