#if DEBUG
    import DialAdapterKit
    import Foundation
    import SFSafeSymbols
    import TranslateKit

    @MainActor
    final class HUDTestAdapter {
        struct Output {
            let hud: ActionHUD
            let haptic: DialAdapterOutput.Haptic
        }

        let actions: [DialAction]

        private static let adapterIdentifier = "dial.debug.hud-test"
        private let extensionIdentifier: String

        private var volumeLevel = 0.56
        private var volumeIsMuted = false
        private var brightness = 0.72
        private var panDegrees = 0
        private var gaugeValues: [DemoAction: Float] = [.pan: 0]
        private var stepPosition = 0
        private var boundedStepPosition = 5
        private var positionProgress = 0.42
        private var remainingProgress = 0.28
        private var rotationDegrees = 0.0
        private var color = HUDColorSelection(
            HUDColor(turns: 0.58, saturation: 0.74, brightness: 0.9),
            original: HUDColor(turns: 0.08, saturation: 0.82, brightness: 0.96),
            allowsAlpha: true
        )
        private var colorChannel: HUDColor.Channel = .hue
        private var selectorPositions: [DemoAction: Int] = [:]
        private var timelineFrame = 720
        private var timelineMarkers = [240, 600, 1080, 1800, 3000]
        private var playbackPosition = 97.0
        private var playbackIsPlaying = true
        private var noticeIndex = 0
        private var transportSymbol: SFSymbol = .playpauseFill
        private var transportLabel = #tk("Play or pause")
        private var readoutValue = 125
        private var readoutAsPercent = true
        private var brushSize = 32.0
        private var brushOpacity = 0.78
        private var brushToolIndex = 0
        private var brushColor = HUDColorSelection(
            HUDColor(turns: 0.92, saturation: 0.8, brightness: 0.86),
            original: HUDColor(turns: 0.92, saturation: 0.8, brightness: 0.86),
            allowsAlpha: true
        )

        init() {
            let extensionIdentifier = "\(Self.adapterIdentifier).\(UUID().uuidString)"
            self.extensionIdentifier = extensionIdentifier
            self.actions = DemoAction.allCases.map { demo in
                let declaration = demo.declaration
                return DialAction(
                    name: declaration.name,
                    symbol: declaration.symbol,
                    kind: .adapter(.init(
                        extensionBundleIdentifier: extensionIdentifier,
                        adapterIdentifier: Self.adapterIdentifier,
                        actionID: declaration.id,
                        clickPolicy: declaration.clickPolicy,
                        rotationMode: declaration.rotationMode
                    )),
                    inputDescriptions: declaration.inputDescriptions
                )
            }
        }

        func perform(_ gesture: DialGesture, for action: DialAction) -> ActionHUD? {
            performOutput(gesture, for: action)?.hud
        }

        private func demo(for action: DialAction) -> DemoAction? {
            guard case let .adapter(configuration) = action.kind,
                  configuration.extensionBundleIdentifier == extensionIdentifier,
                  configuration.adapterIdentifier == Self.adapterIdentifier,
                  actions.contains(where: { $0.id == action.id })
            else { return nil }
            return DemoAction(rawValue: configuration.actionID)
        }

        func detentHUD(for action: DialAction) -> ActionHUD? {
            guard let demo = demo(for: action) else { return nil }
            switch demo {
            case .steps: return stepHUD
            case .boundedSteps: return boundedStepHUD(for: action)
            case .tools, .palette, .portal:
                return .selector(items: demo.selectorItems, selectedIndex: selectorPositions[demo, default: 0])
            default: return nil
            }
        }

        func performOutput(_ gesture: DialGesture, for action: DialAction) -> Output? {
            guard let demo = demo(for: action) else { return nil }

            let previousDiscreteState = discreteState(for: demo)
            let hud = switch demo {
            case .volume: volumeHUD(for: gesture)
            case .brightness: brightnessHUD(for: gesture)
            case .pan: panHUD(for: gesture)
            case .steps: stepsHUD(for: gesture)
            case .boundedSteps: boundedStepsHUD(for: gesture, action: action)
            case .position: positionHUD(for: gesture, action: action)
            case .remaining: remainingHUD(for: gesture, action: action)
            case .rotation: rotationHUD(for: gesture, action: action)
            case .color: colorHUD(for: gesture)
            case .tools, .palette, .portal: selectorHUD(for: gesture, demo: demo)
            case .timeline: timelineHUD(for: gesture)
            case .playback: playbackHUD(for: gesture)
            case .notices: noticeHUD(for: gesture)
            case .transport: transportHUD(for: gesture)
            case .readout: readoutHUD(for: gesture)
            case .brush: brushHUD(for: gesture)
            }
            guard let hud else { return nil }

            let isRotation = switch gesture {
            case .rotation, .pressRotation: true
            default: false
            }
            if case let .gauge(gauge) = hud {
                let previous = gaugeValues.updateValue(gauge.value, forKey: demo)
                let pulse = isRotation && gauge.reachedDetent(from: previous)
                return Output(hud: hud, haptic: pulse ? .detent : .none)
            }
            let changedDiscretely = isRotation && previousDiscreteState != nil &&
                previousDiscreteState != discreteState(for: demo)
            return Output(hud: hud, haptic: changedDiscretely ? .detent : .none)
        }

        private func volumeHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                volumeLevel = bounded(volumeLevel + Double(delta) / 360)
            case let .pressRotation(delta, _):
                volumeLevel = bounded(volumeLevel + Double(delta) / 1440)
            case .click:
                volumeIsMuted.toggle()
            case .doubleClick:
                volumeLevel = 0.56
                volumeIsMuted = false
            default:
                return nil
            }
            return .gauge(.volume(level: Float(volumeLevel), muted: volumeIsMuted))
        }

        private func brightnessHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                brightness = bounded(brightness + Double(delta) / 360)
            case let .pressRotation(delta, _):
                brightness = bounded(brightness + Double(delta) / 1800)
            case .click:
                brightness = 0.5
            default:
                return nil
            }
            return .gauge(.init(value: Float(brightness), icon: .symbol(.sunMaxFill)))
        }

        private static func panReadout(_ value: Double) -> String {
            if value == 0 { return #tk("Center") }
            let amount = percent(abs(value))
            return value < 0 ? #tk("Left \(amount)") : #tk("Right \(amount)")
        }

        private static let panSamples = DialAdapterOutput.ReadoutSamples(values: [-1.0, 0, 1].map { panReadout($0) })

        private func panHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _), let .pressRotation(delta, _):
                panDegrees = min(180, max(-180, panDegrees + delta))
            case .click:
                panDegrees = 0
            default:
                return nil
            }
            let centerRadius = 3
            let distance = max(0, abs(panDegrees) - centerRadius)
            let pan = Double(panDegrees.signum() * distance) / Double(180 - centerRadius)
            return .gauge(.init(
                value: Float(pan),
                icon: .symbol(.rotateRight),
                readout: Self.panReadout(pan),
                label: #tk("Stereo pan"),
                style: .bipolar,
                readoutSamples: Self.panSamples
            ))
        }

        private static let stepCount = 12

        private var stepHUD: ActionHUD {
            .steps(symbol: .keyboard, detents: .init(position: stepPosition, count: Self.stepCount))
        }

        private func stepsHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _), let .pressRotation(delta, _):
                stepPosition = wrapped(stepPosition + delta, count: Self.stepCount)
            case .click:
                stepPosition = 0
            default:
                return nil
            }
            return stepHUD
        }

        private func boundedStepHUD(for action: DialAction) -> ActionHUD? {
            adapterHUD(.boundedSteps(position: boundedStepPosition, count: Self.stepCount), for: action)
        }

        private func boundedStepsHUD(for gesture: DialGesture, action: DialAction) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _), let .pressRotation(delta, _):
                boundedStepPosition = min(Self.stepCount - 1, max(0, boundedStepPosition + delta))
            case .click:
                boundedStepPosition = 0
            default:
                return nil
            }
            return boundedStepHUD(for: action)
        }

        private func positionHUD(for gesture: DialGesture, action: DialAction) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                positionProgress = bounded(positionProgress + Double(delta) / 360)
            case let .pressRotation(delta, _):
                positionProgress = bounded(positionProgress + Double(delta) / 1800)
            case .click:
                positionProgress = 0.5
            default:
                return nil
            }
            return adapterHUD(
                .position(progress: positionProgress, value: Self.percent(positionProgress)),
                subtitle: #tk("Position"),
                for: action
            )
        }

        private func remainingHUD(for gesture: DialGesture, action: DialAction) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                remainingProgress = bounded(remainingProgress + Double(delta) / 360)
            case let .pressRotation(delta, _):
                remainingProgress = bounded(remainingProgress + Double(delta) / 1800)
            case .click:
                remainingProgress = 0
            default:
                return nil
            }
            return adapterHUD(
                .remaining(progress: remainingProgress, value: Self.percent(remainingProgress)),
                subtitle: #tk("Remaining"),
                for: action
            )
        }

        private func rotationHUD(for gesture: DialGesture, action: DialAction) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                rotationDegrees += Double(delta)
            case let .pressRotation(delta, _):
                rotationDegrees += Double(delta) / 4
            case .click:
                rotationDegrees = 0
            default:
                return nil
            }
            return adapterHUD(.rotation(degrees: rotationDegrees), for: action)
        }

        private func colorHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                color.select(colorChannel)
                color.rotate(degrees: Double(delta))
            case let .pressRotation(delta, _):
                color.select(.alpha)
                color.rotate(degrees: Double(delta))
            case .click:
                let channels = color.current.space.channels
                let current = channels.firstIndex(of: colorChannel) ?? 0
                colorChannel = channels[wrapped(current + 1, count: channels.count)]
                color.select(colorChannel)
            case .doubleClick:
                let spaces = HUDColor.Space.allCases
                let current = spaces.firstIndex(of: color.current.space) ?? 0
                color.setSpace(spaces[wrapped(current + 1, count: spaces.count)])
                colorChannel = color.current.space.channels[0]
                color.select(colorChannel)
            case let .pressingChanged(isPressed, _):
                guard !isPressed else { return nil }
                color.select(colorChannel)
            default:
                return nil
            }
            return .color(color)
        }

        private func selectorHUD(for gesture: DialGesture, demo: DemoAction) -> ActionHUD? {
            let items = demo.selectorItems
            var position = selectorPositions[demo, default: 0]
            switch gesture {
            case let .rotation(delta, _), let .pressRotation(delta, _):
                position = wrapped(position + delta, count: items.count)
            case .click:
                position = wrapped(position + 1, count: items.count)
            case .doubleClick:
                position = 0
            default:
                return nil
            }
            selectorPositions[demo] = position
            return .selector(items: items, selectedIndex: position)
        }

        private func timelineHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                timelineFrame = min(Self.timelineFrameCount, max(0, timelineFrame + delta))
            case let .pressRotation(delta, _):
                timelineFrame = min(Self.timelineFrameCount, max(0, timelineFrame + delta * 10))
            case .click:
                if let nearest = timelineMarkers.min(by: { abs($0 - timelineFrame) < abs($1 - timelineFrame) }),
                   abs(nearest - timelineFrame) <= 12 {
                    timelineMarkers.removeAll(where: { $0 == nearest })
                } else {
                    timelineMarkers.append(timelineFrame)
                    timelineMarkers.sort()
                }
            case .doubleClick:
                timelineFrame = 0
                timelineMarkers = [240, 600, 1080, 1800, 3000]
            default:
                return nil
            }
            let total = Double(Self.timelineFrameCount)
            return .timeline(
                progress: Double(timelineFrame) / total,
                timecode: Self.timecode(frame: timelineFrame),
                markers: timelineMarkers.map { Double($0) / total },
                subtitle: #tk("24 fps · hold and release to toggle marker")
            )
        }

        private func playbackHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                playbackPosition = min(Self.playbackDuration, max(0, playbackPosition + Double(delta)))
            case let .pressRotation(delta, _):
                playbackPosition = min(Self.playbackDuration, max(0, playbackPosition + Double(delta) * 10))
            case .click:
                playbackIsPlaying.toggle()
            case .doubleClick:
                playbackPosition = 0
                playbackIsPlaying = false
            default:
                return nil
            }
            return .playback(.init(
                itemID: "hud-test-track",
                position: playbackPosition,
                duration: Self.playbackDuration,
                isPlaying: playbackIsPlaying
            ))
        }

        private func noticeHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _), let .pressRotation(delta, _):
                noticeIndex = wrapped(noticeIndex + delta, count: Self.notices.count)
            case .click:
                noticeIndex = wrapped(noticeIndex + 1, count: Self.notices.count)
            default:
                return nil
            }
            return .mediaNotice(Self.notices[noticeIndex])
        }

        private func transportHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _), let .pressRotation(delta, _):
                guard delta != 0 else { return nil }
                if delta > 0 {
                    transportSymbol = .forwardEndFill
                    transportLabel = #tk("Next track")
                } else {
                    transportSymbol = .backwardEndFill
                    transportLabel = #tk("Previous track")
                }
            case .click:
                transportSymbol = .playpauseFill
                transportLabel = #tk("Play or pause")
            case .doubleClick:
                transportSymbol = .forwardEndFill
                transportLabel = #tk("Next track")
            default:
                return nil
            }
            return .symbol(transportSymbol, label: transportLabel)
        }

        private func readoutHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                readoutValue = min(400, max(10, readoutValue + delta))
            case let .pressRotation(delta, _):
                readoutValue = min(400, max(10, readoutValue + delta * 10))
            case .click:
                readoutAsPercent.toggle()
            case .doubleClick:
                readoutValue = 100
            default:
                return nil
            }
            let value = readoutAsPercent
                ? "\(readoutValue)%"
                : String(format: "%.2f×", Double(readoutValue) / 100)
            return .readout(value: value, subtitle: #tk("Canvas zoom"))
        }

        private static func pixels(_ value: Double) -> String {
            let number = value.formatted(.number.precision(.fractionLength(1)))
            return #tk("\(number) px")
        }

        private func brushHUD(for gesture: DialGesture) -> ActionHUD? {
            switch gesture {
            case let .rotation(delta, _):
                brushSize = min(200, max(1, brushSize + Double(delta) / 4))
                return .gauge(.init(
                    value: Float((brushSize - 1) / 199),
                    icon: .symbol(.paintbrushFill),
                    readout: Self.pixels(brushSize),
                    label: #tk("Brush size"),
                    readoutSamples: .init(values: [Self.pixels(200)])
                ))
            case let .pressRotation(delta, _):
                brushOpacity = bounded(brushOpacity + Double(delta) / 360)
                return .gauge(.init(
                    value: Float(brushOpacity),
                    icon: .symbol(.paintbrushFill),
                    readout: Self.percent(brushOpacity),
                    label: #tk("Brush opacity")
                ))
            case .click:
                brushToolIndex = wrapped(brushToolIndex + 1, count: Self.brushTools.count)
                return .selector(items: Self.brushTools, selectedIndex: brushToolIndex)
            case .doubleClick:
                brushColor.rotate(degrees: 30)
                return .color(brushColor)
            default:
                return nil
            }
        }

        private func adapterHUD(
            _ feedback: DialAdapterFeedback,
            subtitle: String? = nil,
            for action: DialAction
        ) -> ActionHUD? {
            ActionHUD.adapter(.init(displaySubtitle: subtitle, feedback: feedback), action: action)
        }

        private func discreteState(for demo: DemoAction) -> DiscreteState? {
            switch demo {
            case .steps: .position(stepPosition)
            case .boundedSteps: .position(boundedStepPosition)
            case .tools, .palette, .portal: .position(selectorPositions[demo, default: 0])
            case .notices: .position(noticeIndex)
            case .transport: .symbol(transportSymbol.rawValue)
            default: nil
            }
        }

        private enum DiscreteState: Equatable {
            case position(Int)
            case symbol(String)
        }

        private func bounded(_ value: Double) -> Double {
            min(1, max(0, value))
        }

        private static func percent(_ value: Double) -> String {
            "\(Int((value * 100).rounded()))%"
        }

        private func wrapped(_ value: Int, count: Int) -> Int {
            let remainder = value % count
            return remainder < 0 ? remainder + count : remainder
        }

        private static let timelineFrameCount = 3600
        private static let playbackDuration = 245.0
        private static let notices: [MediaNotice] = [
            .needsAccess, .noPlayer, .multiplePlayers, .unsupported, .unavailable
        ]
        fileprivate static let brushTools = [
            DialAdapterChoice(name: #tk("Brush"), symbol: .paintbrushFill),
            DialAdapterChoice(name: #tk("Eraser"), symbol: .eraserFill),
            DialAdapterChoice(name: #tk("Eyedropper"), symbol: .eyedropper)
        ]

        private static func timecode(frame: Int) -> String {
            let seconds = frame / 24
            return String(format: "00:%02d:%02d:%02d", seconds / 60, seconds % 60, frame % 24)
        }
    }

    @MainActor
    private enum DemoAction: String, CaseIterable, Hashable {
        case volume
        case brightness
        case pan
        case steps
        case boundedSteps = "bounded-steps"
        case position
        case remaining
        case rotation
        case color
        case tools = "selector-tools"
        case palette = "selector-palette"
        case portal = "selector-portal"
        case timeline
        case playback
        case notices
        case transport
        case readout
        case brush

        var declaration: DialAdapterAction {
            switch self {
            case .volume:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Volume"),
                    symbol: .speakerWave2Fill,
                    inputDescriptions: Self.continuousDescriptions(
                        clockwise: #tk("Raise the simulated volume."),
                        counterclockwise: #tk("Lower the simulated volume."),
                        click: #tk("Toggle simulated mute."),
                        pressed: #tk("Adjust the simulated volume more precisely.")
                    ) + [Self.doubleClick(#tk("Restore the default volume and unmute."))],
                    description: #tk("Exercises the continuous volume gauge and mute state."),
                    clickPolicy: .exclusiveDoubleClick
                )
            case .brightness:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Brightness"),
                    symbol: .sunMaxFill,
                    inputDescriptions: Self.continuousDescriptions(
                        clockwise: #tk("Raise the simulated display brightness."),
                        counterclockwise: #tk("Lower the simulated display brightness."),
                        click: #tk("Reset brightness to 50%."),
                        pressed: #tk("Adjust the simulated brightness while pressed.")
                    ),
                    description: #tk("Exercises the display brightness gauge.")
                )
            case .pan:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Stereo Pan"),
                    symbol: .rotateRight,
                    inputDescriptions: Self.continuousDescriptions(
                        clockwise: #tk("Pan the simulated signal right."),
                        counterclockwise: #tk("Pan the simulated signal left."),
                        click: #tk("Center the simulated signal."),
                        pressed: #tk("Adjust the simulated stereo pan while pressed.")
                    ),
                    description: #tk("Exercises the bipolar gauge through its full signed range.")
                )
            case .steps:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Detents"),
                    symbol: .keyboard,
                    inputDescriptions: Self.steppedDescriptions(
                        clockwise: #tk("Move to the next of 12 wrapping detents."),
                        counterclockwise: #tk("Move to the previous of 12 wrapping detents."),
                        click: #tk("Return to the first detent.")
                    ),
                    description: #tk("Exercises a wrapping 12-step indicator."),
                    rotationMode: .stepped
                )
            case .boundedSteps:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Bounded Detents"),
                    symbol: .keyboard,
                    inputDescriptions: Self.steppedDescriptions(
                        clockwise: #tk("Move toward the last of 12 bounded detents."),
                        counterclockwise: #tk("Move toward the first of 12 bounded detents."),
                        click: #tk("Return to the first detent.")
                    ),
                    description: #tk("Exercises a non-wrapping 12-step indicator."),
                    rotationMode: .stepped
                )
            case .position:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Position"),
                    symbol: .dialMedium,
                    inputDescriptions: Self.continuousDescriptions(
                        clockwise: #tk("Move the simulated position forward."),
                        counterclockwise: #tk("Move the simulated position backward."),
                        click: #tk("Center the simulated position."),
                        pressed: #tk("Adjust the simulated position more precisely.")
                    ),
                    description: #tk("Exercises a bounded gauge that highlights only its current position.")
                )
            case .remaining:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Remaining"),
                    symbol: .clockArrowTriangleheadCounterclockwiseRotate90,
                    inputDescriptions: Self.continuousDescriptions(
                        clockwise: #tk("Raise the simulated value."),
                        counterclockwise: #tk("Lower the simulated value."),
                        click: #tk("Reset the simulated value."),
                        pressed: #tk("Adjust the simulated value more precisely.")
                    ),
                    description: #tk("Exercises a gauge that highlights from its value to the maximum.")
                )
            case .rotation:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Infinite Rotation"),
                    symbol: .rotateRight,
                    inputDescriptions: Self.continuousDescriptions(
                        clockwise: #tk("Rotate the simulated object clockwise without a limit."),
                        counterclockwise: #tk("Rotate the simulated object counterclockwise without a limit."),
                        click: #tk("Return the simulated rotation to its origin."),
                        pressed: #tk("Rotate the simulated object more precisely.")
                    ),
                    description: #tk("Exercises unbounded rotation without a numerical readout.")
                )
            case .color:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Color"),
                    symbol: .eyedropper,
                    inputDescriptions: [
                        Self.clockwise(#tk("Raise the selected color channel.")),
                        Self.counterclockwise(#tk("Lower the selected color channel.")),
                        Self.click(#tk("Select the next channel in the current color space.")),
                        Self.doubleClick(#tk("Switch to the next color space.")),
                        Self.pressClockwise(#tk("Raise alpha while pressed.")),
                        Self.pressCounterclockwise(#tk("Lower alpha while pressed.")),
                        .init(input: .release, title: #tk("Release"), description: #tk("Return to the selected color channel."))
                    ],
                    description: #tk("Exercises channels, alpha, color comparison, and color-space switching."),
                    clickPolicy: .exclusiveDoubleClick
                )
            case .tools:
                selectorDeclaration(
                    name: #tk("HUD: 3 Tools"),
                    symbol: .paintbrushFill,
                    description: #tk("Exercises a compact three-item selector.")
                )
            case .palette:
                selectorDeclaration(
                    name: #tk("HUD: 8 Swatches"),
                    symbol: .eyedropper,
                    description: #tk("Exercises a medium eight-item selector.")
                )
            case .portal:
                selectorDeclaration(
                    name: #tk("HUD: 24-Item Portal"),
                    symbol: .dialMedium,
                    description: #tk("Exercises the selector portal at its 24-item capacity.")
                )
            case .timeline:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Timecode"),
                    symbol: .clockArrowTriangleheadCounterclockwiseRotate90,
                    inputDescriptions: Self.continuousDescriptions(
                        clockwise: #tk("Move the simulated playhead forward by frames."),
                        counterclockwise: #tk("Move the simulated playhead backward by frames."),
                        click: #tk("Add or remove a marker at the playhead."),
                        pressed: #tk("Move the simulated playhead in ten-frame increments.")
                    ) + [Self.doubleClick(#tk("Return to the start and restore the sample markers."))],
                    description: #tk("Exercises timecode, progress, and multiple timeline markers."),
                    clickPolicy: .exclusiveDoubleClick
                )
            case .playback:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Playback"),
                    symbol: .playpauseFill,
                    inputDescriptions: Self.continuousDescriptions(
                        clockwise: #tk("Seek the simulated track forward."),
                        counterclockwise: #tk("Seek the simulated track backward."),
                        click: #tk("Toggle simulated playback."),
                        pressed: #tk("Seek the simulated track in ten-second increments.")
                    ) + [Self.doubleClick(#tk("Stop and return the simulated track to the start."))],
                    description: #tk("Exercises playback progress and playing or paused state."),
                    clickPolicy: .exclusiveDoubleClick
                )
            case .notices:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Media Notices"),
                    symbol: .playpauseFill,
                    inputDescriptions: Self.steppedDescriptions(
                        clockwise: #tk("Show the next media notice."),
                        counterclockwise: #tk("Show the previous media notice."),
                        click: #tk("Advance to the next media notice.")
                    ),
                    description: #tk("Exercises every media notice state."),
                    rotationMode: .stepped
                )
            case .transport:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Transport Symbol"),
                    symbol: .forwardEndFill,
                    inputDescriptions: Self.steppedDescriptions(
                        clockwise: #tk("Show the next-track symbol."),
                        counterclockwise: #tk("Show the previous-track symbol."),
                        click: #tk("Show the play-or-pause symbol.")
                    ) + [Self.doubleClick(#tk("Show the next-track symbol."))],
                    description: #tk("Exercises symbolic notices and their labels."),
                    clickPolicy: .exclusiveDoubleClick,
                    rotationMode: .stepped
                )
            case .readout:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Zoom Readout"),
                    symbol: .arrowUpAndDown,
                    inputDescriptions: Self.continuousDescriptions(
                        clockwise: #tk("Increase the simulated canvas zoom."),
                        counterclockwise: #tk("Decrease the simulated canvas zoom."),
                        click: #tk("Switch between percent and multiplier formats."),
                        pressed: #tk("Adjust the simulated zoom in larger increments.")
                    ) + [Self.doubleClick(#tk("Reset the simulated zoom to 100%."))],
                    description: #tk("Exercises the text readout with alternate value formats."),
                    clickPolicy: .exclusiveDoubleClick
                )
            case .brush:
                .init(
                    id: rawValue,
                    name: #tk("HUD: Brush Group"),
                    symbol: .paintbrushFill,
                    inputDescriptions: [
                        Self.clockwise(#tk("Increase simulated brush size.")),
                        Self.counterclockwise(#tk("Decrease simulated brush size.")),
                        Self.click(#tk("Select the next brush tool.")),
                        Self.doubleClick(#tk("Advance the simulated brush color.")),
                        Self.pressClockwise(#tk("Increase simulated brush opacity.")),
                        Self.pressCounterclockwise(#tk("Decrease simulated brush opacity."))
                    ],
                    description: #tk("Exercises size, opacity, tool selection, and color in one composite action."),
                    clickPolicy: .exclusiveDoubleClick
                )
            }
        }

        var selectorItems: [DialAdapterChoice] {
            switch self {
            case .tools:
                HUDTestAdapter.brushTools
            case .palette: Self.swatches
            case .portal: Self.slots
            default: []
            }
        }

        private static let swatches = [
            DialAdapterChoice(name: #tk("Red"), symbol: .circleFill),
            DialAdapterChoice(name: #tk("Orange"), symbol: .eyedropper),
            DialAdapterChoice(name: #tk("Yellow"), symbol: .sunMaxFill),
            DialAdapterChoice(name: #tk("Green"), symbol: .paintbrushFill),
            DialAdapterChoice(name: #tk("Blue"), symbol: .dialMedium),
            DialAdapterChoice(name: #tk("Indigo"), symbol: .squareOnSquare),
            DialAdapterChoice(name: #tk("Violet"), symbol: .eraserFill),
            DialAdapterChoice(name: #tk("Gray"), symbol: .keyboard)
        ]

        private static let slots: [DialAdapterChoice] = {
            let symbols: [SFSymbol] = [
                .paintbrushFill, .eraserFill, .eyedropper, .sunMaxFill,
                .playpauseFill, .forwardEndFill, .backwardEndFill, .keyboard
            ]
            return (1 ... 24).map { index in
                DialAdapterChoice(name: String(localized: "Slot \(index)"), symbol: symbols[(index - 1) % symbols.count])
            }
        }()

        private func selectorDeclaration(name: String, symbol: SFSymbol, description: String) -> DialAdapterAction {
            .init(
                id: rawValue,
                name: name,
                symbol: symbol,
                inputDescriptions: Self.steppedDescriptions(
                    clockwise: #tk("Select the next item."),
                    counterclockwise: #tk("Select the previous item."),
                    click: #tk("Advance to the next item.")
                ) + [Self.doubleClick(#tk("Return to the first item."))],
                description: description,
                clickPolicy: .exclusiveDoubleClick,
                rotationMode: .stepped
            )
        }

        private static func continuousDescriptions(
            clockwise: String,
            counterclockwise: String,
            click: String,
            pressed: String
        ) -> [DialActionInputDescription] {
            [
                Self.clockwise(clockwise),
                Self.counterclockwise(counterclockwise),
                Self.click(click),
                pressClockwise(pressed),
                pressCounterclockwise(pressed)
            ]
        }

        private static func steppedDescriptions(
            clockwise: String,
            counterclockwise: String,
            click: String
        ) -> [DialActionInputDescription] {
            [Self.clockwise(clockwise), Self.counterclockwise(counterclockwise), Self.click(click)]
        }

        private static func clockwise(_ description: String) -> DialActionInputDescription {
            .init(input: .rotateClockwise, title: #tk("Rotate clockwise"), description: description)
        }

        private static func counterclockwise(_ description: String) -> DialActionInputDescription {
            .init(input: .rotateCounterclockwise, title: #tk("Rotate counterclockwise"), description: description)
        }

        private static func pressClockwise(_ description: String) -> DialActionInputDescription {
            .init(input: .pressRotateClockwise, title: #tk("Press and rotate clockwise"), description: description)
        }

        private static func pressCounterclockwise(_ description: String) -> DialActionInputDescription {
            .init(input: .pressRotateCounterclockwise, title: #tk("Press and rotate counterclockwise"), description: description)
        }

        private static func click(_ description: String) -> DialActionInputDescription {
            .init(input: .click, title: #tk("Click"), description: description)
        }

        private static func doubleClick(_ description: String) -> DialActionInputDescription {
            .init(input: .doubleClick, title: #tk("Double click"), description: description)
        }
    }
#endif
