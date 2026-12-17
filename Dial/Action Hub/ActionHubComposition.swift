import SwiftUI

struct ActionHubStage<Indicator: View, Content: View>: View {
    let size: CGFloat
    private let indicator: Indicator
    private let content: Content

    init(
        size: CGFloat,
        @ViewBuilder indicator: () -> Indicator,
        @ViewBuilder content: () -> Content
    ) {
        self.size = size
        self.indicator = indicator()
        self.content = content()
    }

    var body: some View {
        ZStack {
            DialGlassPlate(layer: .stage)
            indicator
            content
        }
        .frame(width: size, height: size)
    }
}

struct ActionHubReadout<Primary: View, Detail: View>: View {
    let size: CGFloat
    let spacing: CGFloat
    private let primary: Primary
    private let detail: Detail

    init(
        size: CGFloat,
        spacing: CGFloat? = nil,
        @ViewBuilder primary: () -> Primary,
        @ViewBuilder detail: () -> Detail
    ) {
        self.size = size
        self.spacing = spacing ?? size * 0.04
        self.primary = primary()
        self.detail = detail()
    }

    var body: some View {
        VStack(spacing: spacing) {
            primary
            detail
        }
        .frame(width: max(0, size - 20))
    }
}
