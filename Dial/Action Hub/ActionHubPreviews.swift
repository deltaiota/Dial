#if DEBUG
    import Defaults
    import SFSafeSymbols
    import SwiftUI
    import TranslateKit

    struct ActionHubGallery: View {
        @Bindable var model: DialInputInspectorModel
        @Default(.dialMenuStageSize) private var size
        @Default(.dialMenuThickness) private var thickness
        @Default(.steppedActionStepsPerRotation) private var steps
        @State private var simulatePress = false
        @State private var original: ActionHue?

        var body: some View {
            let progress = model.previewRotation / 360
            let count = SteppedRotationConfiguration.normalizedStepsPerRotation(steps)
            let pressed = model.physicalButtonIsPressed || simulatePress
            let frame = Int(progress * 24 * 60)
            let current = ActionHue(turns: progress)
            let hue = ActionHUD.hue(current, original: original)
            VStack(spacing: 20) {
                HStack(spacing: 24) {
                    stage(.gauge(.volume(level: Float(progress), muted: pressed)))
                    stage(.steps(symbol: .keyboard, detents: .init(position: Int(progress * Double(count)), count: count)))
                    stage(.playback(.init(itemID: "Preview", position: progress * 7384, duration: 7384, isPlaying: !pressed)))
                }
                HStack(spacing: 24) {
                    stage(.symbol(pressed ? .backwardEndFill : .forwardEndFill, label: pressed ? #tk("Previous track") : #tk("Next track")))
                    ZStack {
                        ActionHubExpandedStage(size: size, thickness: thickness, hud: hue, isPresented: true) {}
                        stage(hue)
                    }
                    stage(.readout(
                        value: String(format: "01:%02d:%02d:%02d", frame / 1440, frame / 24 % 60, frame % 24),
                        subtitle: "DaVinci Resolve"
                    ))
                }
                HStack(spacing: 16) {
                    Slider(value: $model.previewRotation, in: 0 ... 360) { Text("Rotation") }
                    Toggle("Pressed", isOn: $simulatePress)
                    Toggle("Compare", isOn: Binding(
                        get: { original != nil },
                        set: { original = $0 ? current : nil }
                    ))
                    .help("Keep the current color below the new color as you turn.")
                }
                .frame(width: 460)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }

        private func stage(_ hud: ActionHUD) -> some View {
            ActionHubStage(size: size, hud: hud, accent: ThemeColorController.shared.accentStyle) {}
        }
    }

    #Preview("Action Hub Gallery") {
        @Previewable @State var model = DialInputInspectorModel()
        ActionHubGallery(model: model)
            .frame(width: 720, height: 520)
            .onAppear { model.previewRotation = 225 }
    }

    #Preview("Hue comparison") {
        @Previewable @State var turns = 0.65
        let current = ActionHue(turns: turns)
        let original = ActionHue(turns: 0.12, saturation: 0.8)
        VStack {
            HStack(spacing: 24) {
                ForEach([false, true], id: \.self) { compare in
                    DialMenuContentView(
                        actions: [], selectedIndex: 0, selectionPosition: 0, rotationMode: .selectionFan,
                        hud: .hue(current, original: compare ? original : nil)
                    )
                }
            }
            Slider(value: $turns).accessibilityLabel("Hue")
        }
        .padding(24)
    }

    #Preview("Playback and notices") {
        VStack(spacing: 18) {
            HStack(spacing: 18) {
                ForEach([84, 112, 148], id: \.self) { size in
                    ActionHubStage(
                        size: CGFloat(size),
                        hud: .playback(.init(itemID: "Preview", position: 3723, duration: 7384, isPlaying: size != 112)),
                        accent: AnyShapeStyle(Color.accentColor)
                    ) {}
                }
            }
            HStack(spacing: 14) {
                ForEach([MediaNotice.needsAccess, .noPlayer, .multiplePlayers, .unsupported, .unavailable], id: \.self) { notice in
                    ActionHubStage(size: 84, hud: .mediaNotice(notice), accent: AnyShapeStyle(Color.accentColor)) {}
                }
            }
        }
        .padding(24)
    }
#endif
