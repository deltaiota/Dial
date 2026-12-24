import SwiftUI

struct DialGlassPlate: View {
    enum Layer { case base, stage }

    let layer: Layer
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = Circle()
        ZStack {
            if reduceTransparency {
                let color: NSColor = layer == .stage ? .controlBackgroundColor : .windowBackgroundColor
                shape.fill(Color(nsColor: color))
            } else if #available(macOS 26, *) {
                Color.clear.glassEffect(.regular, in: shape)
            } else if layer == .stage {
                shape.fill(.thickMaterial)
            } else {
                shape.fill(.regularMaterial)
            }
            if contrast == .increased || reduceTransparency {
                shape.stroke(.primary.opacity(contrast == .increased ? 0.55 : 0.18))
            }
        }
        .accessibilityHidden(true)
    }
}
