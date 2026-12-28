#if DEBUG
    import Defaults
    import DialAdapterKit
    import Luminare
    import SFSafeSymbols
    import SwiftUI
    import TranslateKit

    struct ActionHUDGallery: View {
        @Bindable var model: DialInputInspectorModel
        @Default(.dialMenuStageSize) private var size
        @Default(.dialMenuThickness) private var thickness
        @Default(.dialMenuRotationMode) private var rotationMode
        @Default(.steppedActionStepsPerRotation) private var steps
        @State private var simulatePress = false

        var body: some View {
            let progress = model.previewRotation / 360
            let count = SteppedRotationConfiguration.normalizedStepsPerRotation(steps)
            let pressed = model.physicalButtonIsPressed || simulatePress
            let frame = Int(progress * 24 * 60)
            let color = ActionHUD.color(model.previewColor)
            VStack(spacing: 8) {
                HStack(spacing: 24) {
                    stage(.gauge(.volume(level: Float(progress), muted: pressed)))
                    stage(.steps(symbol: .keyboard, detents: .init(position: Int(progress * Double(count)), count: count)))
                    stage(.playback(.init(itemID: "Preview", position: progress * 7384, duration: 7384, isPlaying: !pressed)))
                }
                HStack(spacing: 24) {
                    stage(.symbol(pressed ? .backwardEndFill : .forwardEndFill, label: pressed ? #tk("Previous track") : #tk("Next track")))
                    ZStack {
                        ActionHUDExpandedStage(size: size, thickness: thickness, hud: color, isPresented: true, rotationMode: rotationMode) {}
                        stage(color)
                    }
                    if pressed {
                        stage(.timeline(
                            progress: progress,
                            timecode: String(format: "01:%02d:%02d:%02d", frame / 1440, frame / 24 % 60, frame % 24),
                            markers: [0.08, 0.22, 0.37, 0.5, 0.86],
                            subtitle: #tk("24 fps")
                        ))
                    } else {
                        let angle = Int(model.previewRotation.rounded()) - 180
                        stage(.gauge(.init(value: Float(angle) / 180, icon: .symbol(.rotateRight), readout: "\(angle)°", label: #tk("Rotation"), style: .bipolar)))
                    }
                }
                HStack(spacing: 16) {
                    LuminareSlider("Rotation", value: Binding(
                        get: { model.previewRotation },
                        set: {
                            model.previewRotation = $0
                            model.previewColor.setFraction($0 / 360)
                        }
                    ), in: 0 ... 360, format: .number.precision(.fractionLength(0)))
                    LuminareToggle("Pressed", isOn: $simulatePress).fixedSize()
                }
                .frame(width: 530)
                HUDColorControls(selection: $model.previewColor)
                    .onChange(of: model.previewColor.channel) {
                        model.previewRotation = model.previewColor.fraction * 360
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }

        private func stage(_ hud: ActionHUD) -> some View {
            ActionHUDStage(size: size, hud: hud, accent: ThemeColorController.shared.accentStyle, buttonDown: model.physicalButtonIsPressed) {}
        }
    }

    private struct HUDColorControls: View {
        @Binding var selection: HUDColorSelection

        var body: some View {
            HStack(spacing: 16) {
                LuminareCompactPicker(selection: Binding(
                    get: { selection.current.space },
                    set: { selection.setSpace($0) }
                )) {
                    ForEach(HUDColor.Space.allCases, id: \.self) { space in
                        Text(verbatim: space.rawValue).tag(space)
                    }
                }
                .luminareCompactPickerStyle(.menu)
                .accessibilityLabel("Color space")
                .fixedSize()
                LuminareCompactPicker(selection: Binding(
                    get: { selection.channel },
                    set: { selection.select($0) }
                )) {
                    ForEach(selection.channels, id: \.self) { channel in
                        Text(verbatim: channel.label).tag(channel)
                    }
                }
                .luminareCompactPickerStyle(.segmented)
                .accessibilityLabel("Channel")
                .labelsHidden()
                .frame(width: 176, height: 34)
                LuminareToggle("Alpha", isOn: Binding(
                    get: { selection.allowsAlpha },
                    set: { selection.setAllowsAlpha($0) }
                ))
                .fixedSize()
                LuminareToggle("Compare", isOn: Binding(
                    get: { selection.original != nil },
                    set: { selection.compare($0) }
                ))
                .fixedSize()
                .help("Keep the original color in the smaller circle as you turn.")
            }
        }
    }

    #Preview("Action HUD Gallery") {
        @Previewable @State var model = DialInputInspectorModel()
        ActionHUDGallery(model: model)
            .frame(width: 720, height: 520)
            .onAppear {
                model.previewRotation = 225
                model.previewColor.setFraction(225 / 360)
            }
    }

    #Preview("Dial indicators") {
        @Previewable @State var progress = 0.35
        let indicators: [ActionHUD] = [
            .steps(symbol: .keyboard, detents: .init(position: Int((progress * 8).rounded()), count: 9, wraps: false)),
            .gauge(.init(value: Float(progress), icon: .symbol(.sunMaxFill), style: .position)),
            .gauge(.init(value: Float(progress), icon: .symbol(.hourglass), style: .remaining)),
            .rotation(symbol: .rotateRight, degrees: 720 * progress, label: #tk("Rotation"))
        ]
        VStack {
            HStack {
                ForEach(indicators.indices, id: \.self) { index in
                    ActionHUDStage(size: 112, hud: indicators[index], accent: AnyShapeStyle(Color.accentColor)) {}
                }
            }
            Slider(value: $progress) { Text("Position") }
        }
        .padding(24)
    }

    #Preview("Selector") {
        let tools = [
            DialAdapterChoice(name: #tk("Brush"), symbol: .paintbrushFill),
            DialAdapterChoice(name: #tk("Eraser"), symbol: .eraserFill),
            DialAdapterChoice(name: #tk("Eyedropper"), symbol: .eyedropper)
        ]
        HStack {
            ForEach(1 ... tools.count, id: \.self) { count in
                DialMenuContentView(
                    actions: [], selectedIndex: 0, selectionPosition: 0, rotationMode: .selectionFan,
                    hud: .selector(items: Array(tools.prefix(count)), selectedIndex: 0)
                )
            }
        }
        .padding(24)
    }

    #Preview("Portal") {
        @Previewable @State var position = 9.0
        let symbols: [SFSymbol] = [
            ._1Circle, ._2Circle, ._3Circle, ._4Circle, ._5Circle, ._6Circle, ._7Circle, ._8Circle,
            ._9Circle, ._10Circle, ._11Circle, ._12Circle, ._13Circle, ._14Circle, ._15Circle, ._16Circle
        ]
        let items = symbols.enumerated().map { DialAdapterChoice(name: ($0.offset + 1).formatted(), symbol: $0.element) }
        let index = Int(position) % items.count
        VStack {
            HStack {
                ForEach(DialMenuRotationMode.allCases, id: \.self) { mode in
                    DialMenuContentView(
                        actions: [], selectedIndex: 0, selectionPosition: 0, selectorPosition: Int(position), rotationMode: mode,
                        hud: .selector(items: items, selectedIndex: index)
                    )
                }
            }
            Slider(value: $position, in: 0 ... 31, step: 1) { Text("Selection") }
        }
        .padding(24)
    }

    #Preview("Color comparison") {
        @Previewable @State var selection = HUDColorSelection(
            .init(turns: 0.65), original: .init(turns: 0.12, saturation: 0.8), allowsAlpha: true
        )
        VStack(spacing: 16) {
            DialMenuContentView(
                actions: [], selectedIndex: 0, selectionPosition: 0, rotationMode: .selectionFan,
                hud: .color(selection)
            )
            Slider(value: Binding(get: { selection.fraction }, set: { selection.setFraction($0) }))
                .accessibilityLabel("Channel value")
            HUDColorControls(selection: $selection)
        }
        .padding(24)
    }

    #Preview("Playback and notices") {
        VStack(spacing: 18) {
            HStack(spacing: 18) {
                ForEach([84, 112, 148], id: \.self) { size in
                    ActionHUDStage(
                        size: CGFloat(size),
                        hud: .playback(.init(itemID: "Preview", position: 3723, duration: 7384, isPlaying: size != 112)),
                        accent: AnyShapeStyle(Color.accentColor)
                    ) {}
                }
            }
            HStack(spacing: 14) {
                ForEach([MediaNotice.needsAccess, .noPlayer, .multiplePlayers, .unsupported, .unavailable], id: \.self) { notice in
                    ActionHUDStage(size: 84, hud: .mediaNotice(notice), accent: AnyShapeStyle(Color.accentColor)) {}
                }
            }
        }
        .padding(24)
    }
#endif
