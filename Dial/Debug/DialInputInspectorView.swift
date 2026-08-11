#if DEBUG
    import DialAdapterKit
    import Observation
    import SwiftUI

    struct DialInputInspectorView: View {
        @Bindable var model: DialInputInspectorModel

        var body: some View {
            VStack(spacing: 0) {
                header
                Divider()
                statusStrip
                Divider()
                HSplitView {
                    rawReportPane
                        .frame(minWidth: 400)
                    actionPane
                        .frame(minWidth: 400)
                }
            }
            .background(.ultraThinMaterial)
        }

        private var header: some View {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg.rectangle")
                    .font(.title2)
                    .foregroundStyle(.cyan)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 7) {
                        Text("Dial Input Inspector")
                            .font(.headline)
                        Text("DEBUG")
                            .font(.caption2.monospaced().weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.cyan.opacity(0.16), in: .rect(cornerRadius: 4))
                            .foregroundStyle(.cyan)
                    }
                    Text("Physical HID reports → recognized, type-safe actions")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Click policy", selection: $model.clickPolicy) {
                    Text("Single only").tag(DialClickPolicy.singleOnly)
                    Text("Additive").tag(DialClickPolicy.additiveDoubleClick)
                    Text("Exclusive").tag(DialClickPolicy.exclusiveDoubleClick)
                }
                .pickerStyle(.segmented)
                .frame(width: 300)

                Button("Clear", systemImage: "trash") {
                    model.clear()
                }
                .buttonStyle(.borderless)
            }
            .padding(16)
        }

        private var statusStrip: some View {
            HStack(spacing: 24) {
                status(
                    "Physical button",
                    value: model.physicalButtonIsPressed ? "Pressed" : "Released",
                    active: model.physicalButtonIsPressed
                )
                status(
                    "Recognized press",
                    value: model.recognizedPressIsActive ? "Active" : "Inactive",
                    active: model.recognizedPressIsActive
                )
                status("Raw reports", value: model.rawReports.count.formatted())
                status("Actions", value: model.actions.count.formatted())
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }

        private var rawReportPane: some View {
            inspectorPane(
                title: "Raw HID reports",
                subtitle: "Newest first",
                count: model.rawReports.count
            ) {
                if model.rawReports.isEmpty {
                    emptyState("Rotate or press the Surface Dial", systemImage: "hockey.puck")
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
                title: "Action reporter",
                subtitle: "Adjacent categories · newest first",
                count: model.actions.count
            ) {
                if model.actionGroups.isEmpty {
                    emptyState("Recognized actions appear here", systemImage: "bolt.horizontal.circle")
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
            title: String,
            subtitle: String,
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
                    Text(report.buttonState == .pressed ? "PRESSED" : "RELEASED")
                        .foregroundStyle(report.buttonState == .pressed ? .orange : .secondary)
                    Spacer()
                    Text("Δ \(signed(report.rotationDelta))°")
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
                            Image(systemName: group.latest.systemImage)
                                .font(.body)
                                .foregroundStyle(color(for: group.latest.tone))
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
                            Image(systemName: "chevron.right")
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
                Image(systemName: action.systemImage)
                    .font(.body)
                    .foregroundStyle(color(for: action.tone))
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

        private func emptyState(_ title: String, systemImage: String) -> some View {
            ContentUnavailableView(title, systemImage: systemImage)
        }

        private func status(_ title: String, value: String, active: Bool = false) -> some View {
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

        private func color(for tone: DialInputInspectorTone) -> Color {
            switch tone {
            case .rotation: .cyan
            case .click: .green
            case .press: .orange
            case .menu: .purple
            case .lifecycle: .secondary
            }
        }

        private func signed(_ value: Int) -> String {
            value >= 0 ? "+\(value)" : value.formatted()
        }
    }
#endif
