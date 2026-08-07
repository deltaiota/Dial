import SwiftUI

struct SettingsPreviewView: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.black.opacity(0.03), Color.cyan.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            DialMenuView(isSettingsPreview: true)
        }
        .overlay(alignment: .bottom) {
            Text("Live preview")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(16)
        }
    }
}
