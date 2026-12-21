import DialAdapterKit
import Luminare
import SwiftUI

struct AdapterActionConfigurationSettings: View {
    @Binding var action: DialAction

    let metadata: DialAdapterMetadata
    let fields: [DialAdapterConfigurationField]

    var body: some View {
        let effectiveValues = values

        LuminareSection("Adapter Settings") {
            ForEach(fields.indices, id: \.self) { index in
                configurationRow(for: fields[index], value: effectiveValues[fields[index].id])
                    .luminareRoundingBehavior(
                        top: index == fields.startIndex,
                        bottom: index == fields.index(before: fields.endIndex)
                    )
            }
        }

        Button("Restore Defaults", action: restoreDefaults)
            .disabled(effectiveValues == defaultValues)
            .buttonStyle(.luminare(overrideUseMainStyle: true))
            .luminareCornerRadius(8)
    }

    @ViewBuilder
    private func configurationRow(
        for field: DialAdapterConfigurationField,
        value: DialAdapterConfigurationValue?
    ) -> some View {
        switch field.kind {
        case .toggle:
            DialToggle(isOn: boolValue(value, for: field.id)) {
                fieldLabel(field)
            }
        case let .number(_, range, step):
            LuminareSlider(
                value: numberValue(value, for: field.id),
                in: range,
                step: step,
                format: .number.precision(.fractionLength(0 ... 6))
            ) {
                fieldLabel(field)
            }
        case let .choice(_, options):
            LuminareCompose {
                Picker("", selection: stringValue(value, for: field.id)) {
                    ForEach(options, id: \.self) { option in
                        Text(verbatim: field.label(forChoice: option)).tag(option)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(Text(field.name))
            } label: {
                fieldLabel(field)
            }
        case .text:
            LuminareCompose {
                TextField("", text: stringValue(value, for: field.id))
                    .labelsHidden()
                    .frame(width: 180)
                    .accessibilityLabel(Text(field.name))
            } label: {
                fieldLabel(field)
            }
        }
    }

    private func fieldLabel(_ field: DialAdapterConfigurationField) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(field.name)
            if let description = field.description, !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var adapterConfiguration: DialAction.AdapterConfiguration? {
        guard case let .adapter(configuration) = action.kind else { return nil }
        return configuration
    }

    private var values: [String: DialAdapterConfigurationValue] {
        guard let adapterConfiguration else { return [:] }
        return metadata.configurationValues(
            for: adapterConfiguration.actionID,
            overrides: adapterConfiguration.configuration
        )
    }

    private var defaultValues: [String: DialAdapterConfigurationValue] {
        guard let adapterConfiguration else { return [:] }
        return metadata.configurationValues(for: adapterConfiguration.actionID, overrides: [:])
    }

    private func boolValue(
        _ configurationValue: DialAdapterConfigurationValue?,
        for fieldID: String
    ) -> Binding<Bool> {
        Binding(
            get: {
                guard case let .bool(value) = configurationValue else { return false }
                return value
            },
            set: { setValue(.bool($0), for: fieldID) }
        )
    }

    private func numberValue(
        _ configurationValue: DialAdapterConfigurationValue?,
        for fieldID: String
    ) -> Binding<Double> {
        Binding(
            get: {
                guard case let .number(value) = configurationValue else { return 0 }
                return value
            },
            set: { setValue(.number($0), for: fieldID) }
        )
    }

    private func stringValue(
        _ configurationValue: DialAdapterConfigurationValue?,
        for fieldID: String
    ) -> Binding<String> {
        Binding(
            get: {
                guard case let .string(value) = configurationValue else { return "" }
                return value
            },
            set: { setValue(.string($0), for: fieldID) }
        )
    }

    private func setValue(_ value: DialAdapterConfigurationValue, for fieldID: String) {
        guard case var .adapter(configuration) = action.kind else { return }
        configuration.configuration[fieldID] = value
        configuration.configuration = metadata.configurationValues(
            for: configuration.actionID,
            overrides: configuration.configuration
        )
        action.kind = .adapter(configuration)
    }

    private func restoreDefaults() {
        guard case var .adapter(configuration) = action.kind else { return }
        configuration.configuration = metadata.configurationValues(for: configuration.actionID, overrides: [:])
        action.kind = .adapter(configuration)
    }
}
