import Luminare
import SwiftUI

struct DialToggle<Label: View>: View {
    @Binding private var isOn: Bool
    private let label: () -> Label
    private let theme = ThemeColorController.shared

    init(
        isOn: Binding<Bool>,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self._isOn = isOn
        self.label = label
    }

    init(
        _ title: LocalizedStringKey,
        isOn: Binding<Bool>
    ) where Label == Text {
        self.init(isOn: isOn) {
            Text(title)
        }
    }

    var body: some View {
        LuminareCompose {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(theme.primary)
                .accentColor(theme.primary)
        } label: {
            HStack(spacing: 4) {
                label()
            }
        }
        .luminareTint(overridingWith: theme.primary)
    }
}
