import Luminare
import SwiftUI

struct AboutSettingsView: View {
    var body: some View {
        LuminareForm {
            LuminareSection {
                VStack(spacing: 12) {
                    Image(systemName: "dial.medium")
                        .font(.system(size: 56, weight: .medium))
                        .foregroundStyle(.tint)
                    Text("Dial")
                        .font(.largeTitle.bold())
                    Text("Surface Dial support for macOS")
                        .foregroundStyle(.secondary)
                    Text("Version 0.1.0")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }
        }
    }
}
