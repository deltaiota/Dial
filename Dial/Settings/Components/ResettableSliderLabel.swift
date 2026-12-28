import Defaults
import Luminare
import SFSafeSymbols
import SwiftUI

struct ResettableSliderLabel: View {
    let title: LocalizedStringKey
    let resetTitle: LocalizedStringKey
    let setting: Default<Double>

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Button { setting.reset() } label: {
                Image(systemSymbol: .arrowCounterclockwise)
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(.rect)
            }
            .buttonStyle(.luminareIcon)
            .frame(width: 18, height: 18)
            .accessibilityLabel(Text(resetTitle))
            .help(Text(resetTitle))
            .disabled(setting.isDefaultValue)
        }
    }
}
