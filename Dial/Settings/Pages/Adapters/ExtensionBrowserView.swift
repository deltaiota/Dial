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
    @Binding var isManagingAdapters: Bool
    let height: CGFloat = 420

    var body: some View {
        LuminareForm {
            VStack(alignment: .center) {
                Text("Manage Adapters")
                    .bold()
            }
            .frame(maxWidth: .infinity)
            
            LuminareSection(outerPadding: 0) {
                ExtensionBrowserView()
                    .background {
                        Rectangle()
                            .fill(.windowBackground)
                    }
                    .clipShape(.rect(cornerRadius: 8))
            }
            .frame(height: height - 112)
            .fixedSize(horizontal: false, vertical: true)

            Button(TK.Action.done) {
                isManagingAdapters = false
            }
            .buttonStyle(.luminare(overrideUseMainStyle: true))
            .luminareCornerRadius(8)
        }
        .frame(width: 520, height: height)
    }
}

#Preview {
    LuminareView {
        ExtensionBrowserSheet(isManagingAdapters: .constant(true))
    }
}
