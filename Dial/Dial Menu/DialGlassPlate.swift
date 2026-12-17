import SwiftUI

struct DialGlassPlate: View {
    enum Layer { case base, stage }

    let layer: Layer
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        material
            .overlay {
                if contrast == .increased || reduceTransparency {
                    Circle().strokeBorder(.primary.opacity(contrast == .increased ? 0.55 : 0.18))
                }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var material: some View {
        if reduceTransparency {
            let color: NSColor = layer == .stage ? .controlBackgroundColor : .windowBackgroundColor
            Circle().fill(Color(nsColor: color))
        } else if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular, in: Circle())
        } else if layer == .stage {
            Circle().fill(.thickMaterial)
        } else {
            Circle().fill(.regularMaterial)
        }
    }
}
