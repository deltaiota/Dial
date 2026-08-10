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
    @Environment(\.luminareCornerRadii) private var cornerRadii

    var body: some View {
        LuminareSection {
            ExtensionBrowserView()
                .clipShape(
                    UnevenRoundedRectangle(
                        cornerRadii: .init(
                            topLeading: cornerRadii.topLeading,
                            bottomLeading: 4,
                            bottomTrailing: 4,
                            topTrailing: cornerRadii.topTrailing
                        )
                    )
                )
                .luminareSectionDisableInnerPadding(true)

            HStack {
                Text("Manage Adapters")
                    .font(.title2.weight(.semibold))

                Spacer()

                Button {
                    isManagingAdapters = false
                } label: {
                    Text(TK.Action.done)
                        .padding(.horizontal)
                        .keyboardShortcut(.escape, modifiers: [])
                }
                .aspectRatio(contentMode: .fit)
            }
            .frame(height: 32)
            .padding()
            .luminareSectionDisableInnerPadding(true)
        }
        .background {
            UnevenRoundedRectangle(cornerRadii: cornerRadii)
                .fill(.windowBackground)
        }
        .luminareFilledStates(.none)
        .frame(width: 520, height: 420)
    }
}

#Preview {
    LuminareView {
        ExtensionBrowserSheet(isManagingAdapters: .constant(true))
    }
}
