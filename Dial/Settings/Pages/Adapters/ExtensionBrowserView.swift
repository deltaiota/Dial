import ExtensionKit
import Luminare
import SwiftUI
import TranslateKit

struct ExtensionBrowserView: NSViewControllerRepresentable {
    func makeNSViewController(context _: Context) -> EXAppExtensionBrowserViewController {
        EXAppExtensionBrowserViewController()
    }

    func updateNSViewController(
        _: EXAppExtensionBrowserViewController,
        context _: Context
    ) {}
}

struct ExtensionBrowserSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LuminareForm {
            Text("Manage Adapters")
                .bold()
                .frame(maxWidth: .infinity)

            LuminareSection(outerPadding: 0) {
                ExtensionBrowserView()
                    .background {
                        Rectangle()
                            .fill(.windowBackground)
                    }
                    .clipShape(.rect(cornerRadius: 8))
            }
            .frame(height: 308)

            Button(TK.Action.done) { dismiss() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.luminare(overrideUseMainStyle: true))
                .luminareCornerRadius(8)
        }
        .frame(width: 520, height: 420)
    }
}

#Preview {
    LuminareView {
        ExtensionBrowserSheet()
    }
}
