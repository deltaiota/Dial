#if DEBUG
    @testable import Dial
    import DialAdapterKit
    import Foundation
    import SFSafeSymbols
    import Testing

    @MainActor
    struct HUDTestAdapterTests {
        private var chinese: Bool { Bundle.main.preferredLocalizations.first == "zh-Hans" }

        @Test func catalogUsesIsolatedInMemoryAdapterActions() throws {
            let first = HUDTestAdapter()
            let second = HUDTestAdapter()

            #expect(first.actions.count == 18)
            #expect(Set(first.actions.map(\.id)).count == first.actions.count)
            #expect(Set(first.actions.map(\.id)).isDisjoint(with: Set(second.actions.map(\.id))))

            let firstConfigurations = try first.actions.map(configuration)
            let secondConfigurations = try second.actions.map(configuration)
            #expect(Set(firstConfigurations.map(\.actionID)).count == first.actions.count)
            #expect(Set(firstConfigurations.map(\.extensionBundleIdentifier)).count == 1)
            #expect(firstConfigurations[0].extensionBundleIdentifier != secondConfigurations[0].extensionBundleIdentifier)
            #expect(firstConfigurations.allSatisfy { $0.adapterIdentifier == "dial.debug.hud-test" })
            #expect(firstConfigurations.allSatisfy { $0.configuration.isEmpty })
            #expect(first.actions.allSatisfy { !$0.inputDescriptions.isEmpty })
            #expect(firstConfigurations.map(\.actionID) == [
                "volume", "brightness", "pan", "steps",
                "bounded-steps", "position", "remaining", "rotation",
                "color", "selector-tools", "selector-palette", "selector-portal",
                "timeline", "playback", "notices", "transport", "readout", "brush"
            ])

            let stepped = Set([
                "steps", "bounded-steps", "selector-tools", "selector-palette", "selector-portal", "notices", "transport"
            ])
            for configuration in firstConfigurations {
                #expect(configuration.rotationMode == (stepped.contains(configuration.actionID) ? .stepped : .continuous))
            }
        }

        @Test func continuousGaugesClampMuteAndCenter() throws {
            let adapter = HUDTestAdapter()
            let volume = try action("volume", in: adapter)
            let brightness = try action("brightness", in: adapter)
            let pan = try action("pan", in: adapter)

            guard case let .gauge(volumeAtMinimum)? = adapter.perform(.rotation(delta: -10000, velocity: 0), for: volume) else {
                Issue.record("Expected the volume gauge")
                return
            }
            #expect(volumeAtMinimum.value == 0)
            #expect(!volumeAtMinimum.muted)
            guard case let .gauge(muted)? = adapter.perform(.click, for: volume) else {
                Issue.record("Expected the muted volume gauge")
                return
            }
            #expect(muted.muted)

            guard case let .gauge(dark)? = adapter.perform(.rotation(delta: -10000, velocity: 0), for: brightness) else {
                Issue.record("Expected the brightness gauge")
                return
            }
            #expect(dark.value == 0)
            guard case let .gauge(fine)? = adapter.perform(.pressRotation(delta: 90, velocity: 0), for: brightness) else {
                Issue.record("Expected fine brightness adjustment")
                return
            }
            #expect(fine.value == 0.05)

            guard case let .gauge(right)? = adapter.perform(.rotation(delta: 90, velocity: 0), for: pan) else {
                Issue.record("Expected the bipolar pan gauge")
                return
            }
            #expect(right.style == .bipolar)
            #expect(right.readout == (chinese ? "右 49%" : "Right 49%"))
            guard case let .gauge(center)? = adapter.perform(.click, for: pan) else {
                Issue.record("Expected the centered pan gauge")
                return
            }
            #expect(center.value == 0)
            #expect(center.readout == (chinese ? "居中" : "Center"))
        }

        @Test(arguments: [-1, 1]) func panCanRestOnEitherSideOfZeroAndExitInSingleDegrees(sign: Int) throws {
            let adapter = HUDTestAdapter()
            let pan = try action("pan", in: adapter)
            func turn(_ degrees: Int) -> ActionGauge? {
                guard case let .gauge(gauge)? = adapter.perform(.rotation(delta: degrees * sign, velocity: 0), for: pan) else { return nil }
                return gauge
            }
            let extreme = try #require(turn(180))
            #expect(extreme.value == Float(sign))
            let near = try #require(turn(-176))
            let right = chinese ? "右 1%" : "Right 1%"
            let left = chinese ? "左 1%" : "Left 1%"
            #expect(near.readout == (sign > 0 ? right : left))
            for _ in 0 ... 6 {
                let centered = try #require(turn(-1))
                #expect(centered.value == 0)
                #expect(centered.readout == (chinese ? "居中" : "Center"))
            }
            let opposite = try #require(turn(-1))
            #expect(opposite.value == -near.value)
            #expect(opposite.readout == (sign > 0 ? left : right))
        }

        @Test func stepsAndEverySelectorWrapInBothDirections() throws {
            let adapter = HUDTestAdapter()
            let steps = try action("steps", in: adapter)

            guard case let .steps(_, detents)? = adapter.perform(.rotation(delta: -1, velocity: 0), for: steps) else {
                Issue.record("Expected detents")
                return
            }
            #expect(detents.position == 11 && detents.count == 12)
            guard case let .steps(_, wrappedDetents)? = adapter.perform(.rotation(delta: 13, velocity: 0), for: steps) else {
                Issue.record("Expected wrapped detents")
                return
            }
            #expect(wrappedDetents.position == 0)

            for (id, count) in [("selector-tools", 3), ("selector-palette", 8), ("selector-portal", 24)] {
                let selector = try action(id, in: adapter)
                guard case let .selector(items, selected)? = adapter.perform(.rotation(delta: -1, velocity: 0), for: selector) else {
                    Issue.record("Expected \(id)")
                    return
                }
                #expect(items.count == count)
                #expect(selected == count - 1)
                guard case let .selector(_, clicked)? = adapter.perform(.click, for: selector) else {
                    Issue.record("Expected clicked \(id)")
                    return
                }
                #expect(clicked == 0)
            }

            let portal = try action("selector-portal", in: adapter)
            guard case let .selector(items, _)? = adapter.perform(.rotation(delta: 1, velocity: 0), for: portal) else {
                Issue.record("Expected portal choices")
                return
            }
            #expect(items[0].symbol != items[1].symbol)
            #expect(items.last?.name == (chinese ? "第 24 项" : "Slot 24"))
        }

        @Test func newAdapterFeedbackDemosPreserveBoundariesAndUnboundedRotation() throws {
            let adapter = HUDTestAdapter()
            let bounded = try action("bounded-steps", in: adapter)
            let position = try action("position", in: adapter)
            let remaining = try action("remaining", in: adapter)
            let rotation = try action("rotation", in: adapter)

            guard case let .steps(_, lowerBound)? = adapter.perform(.rotation(delta: -100, velocity: 0), for: bounded) else {
                Issue.record("Expected bounded detents")
                return
            }
            #expect(lowerBound.position == 0)
            #expect(lowerBound.count == 12)
            #expect(!lowerBound.wraps)
            guard case let .steps(_, upperBound)? = adapter.perform(.rotation(delta: 100, velocity: 0), for: bounded) else {
                Issue.record("Expected the upper bounded detent")
                return
            }
            #expect(upperBound.position == 11)
            #expect(!upperBound.wraps)

            guard case let .gauge(point)? = adapter.perform(.rotation(delta: 10000, velocity: 0), for: position) else {
                Issue.record("Expected the position gauge")
                return
            }
            #expect(point.style == .position)
            #expect(point.value == 1)
            #expect(point.readout == "100%")

            guard case let .gauge(remainder)? = adapter.perform(.rotation(delta: 10000, velocity: 0), for: remaining) else {
                Issue.record("Expected the remaining gauge")
                return
            }
            #expect(remainder.style == .remaining)
            #expect(remainder.value == 1)
            #expect(remainder.readout == "100%")

            guard case let .rotation(symbol, clockwiseDegrees, label)? = adapter.perform(.rotation(delta: 450, velocity: 0), for: rotation) else {
                Issue.record("Expected unbounded clockwise rotation")
                return
            }
            #expect(symbol == .rotateRight)
            #expect(clockwiseDegrees == 450)
            #expect(label == rotation.name)
            guard case let .rotation(_, counterclockwiseDegrees, _)? = adapter.perform(.rotation(delta: -900, velocity: 0), for: rotation) else {
                Issue.record("Expected unbounded counterclockwise rotation")
                return
            }
            #expect(counterclockwiseDegrees == -450)
        }

        @Test(arguments: [-1, 1]) func panPulsesOnceEnteringOrSkippingAcrossCenter(sign: Int) throws {
            let adapter = HUDTestAdapter()
            let pan = try action("pan", in: adapter)
            func pulse(_ degrees: Int) -> Bool {
                isDetent(adapter.performOutput(.rotation(delta: degrees * sign, velocity: 0), for: pan))
            }
            #expect(!pulse(2))
            #expect(!pulse(5))
            #expect(pulse(-4))
            #expect(!pulse(-6))
            #expect(!pulse(-1))
            #expect(pulse(9))
            #expect(!pulse(1))
        }

        @Test(arguments: ["volume", "brightness", "pan", "position", "remaining"])
        func gaugePulsesOnceAtEachLimit(_ id: String) throws {
            let adapter = HUDTestAdapter()
            let gauge = try action(id, in: adapter)
            for sign in [1, -1] {
                #expect(isDetent(adapter.performOutput(.rotation(delta: sign * 720, velocity: 0), for: gauge)))
                #expect(!isDetent(adapter.performOutput(.pressRotation(delta: sign, velocity: 0), for: gauge)))
                #expect(!isDetent(adapter.performOutput(.rotation(delta: -sign * 10, velocity: 0), for: gauge)))
                #expect(isDetent(adapter.performOutput(.pressRotation(delta: sign * 100, velocity: 0), for: gauge)))
            }
        }

        @Test func debugHapticsTrackDiscreteRotationTransitionsWithoutStacking() throws {
            let adapter = HUDTestAdapter()
            let bounded = try action("bounded-steps", in: adapter)
            let tools = try action("selector-tools", in: adapter)
            let transport = try action("transport", in: adapter)
            let position = try action("position", in: adapter)

            #expect(isDetent(adapter.performOutput(.rotation(delta: -100, velocity: 0), for: bounded)))
            #expect(!isDetent(adapter.performOutput(.rotation(delta: -1, velocity: 0), for: bounded)))
            #expect(!isDetent(adapter.performOutput(.rotation(delta: 3, velocity: 0), for: tools)))
            #expect(isDetent(adapter.performOutput(.rotation(delta: 1, velocity: 0), for: tools)))
            #expect(!isDetent(adapter.performOutput(.click, for: tools)))
            #expect(isDetent(adapter.performOutput(.rotation(delta: 1, velocity: 0), for: transport)))
            #expect(!isDetent(adapter.performOutput(.rotation(delta: 1, velocity: 0), for: transport)))
            #expect(isDetent(adapter.performOutput(.rotation(delta: -1, velocity: 0), for: transport)))
            #expect(!isDetent(adapter.performOutput(.rotation(delta: -1, velocity: 0), for: transport)))
            #expect(!isDetent(adapter.performOutput(.rotation(delta: 90, velocity: 0), for: position)))
        }

        @Test func colorSupportsChannelsAlphaAndColorSpaces() throws {
            let adapter = HUDTestAdapter()
            let action = try action("color", in: adapter)

            guard case let .color(channel)? = adapter.perform(.click, for: action) else {
                Issue.record("Expected color channel selection")
                return
            }
            #expect(channel.channel == .saturation)
            #expect(channel.original != nil)

            guard case let .color(alpha)? = adapter.perform(.pressRotation(delta: -36, velocity: 0), for: action) else {
                Issue.record("Expected alpha selection")
                return
            }
            #expect(alpha.channel == .alpha)
            #expect(abs(alpha.current.alpha - 0.9) < 0.0001)

            guard case let .color(released)? = adapter.perform(.pressingChanged(isPressed: false, followsClick: false), for: action) else {
                Issue.record("Expected the regular channel after release")
                return
            }
            #expect(released.channel == .saturation)

            guard case let .color(rgb)? = adapter.perform(.doubleClick, for: action) else {
                Issue.record("Expected color-space switch")
                return
            }
            #expect(rgb.current.space == .rgb)
            #expect(rgb.channel == .red)
        }

        @Test func timecodePlaybackAndNoticeStatesAreInteractive() throws {
            let adapter = HUDTestAdapter()
            let timeline = try action("timeline", in: adapter)
            let playback = try action("playback", in: adapter)
            let notices = try action("notices", in: adapter)

            guard case let .timeline(progress, timecode, markers, subtitle, _)? = adapter.perform(.click, for: timeline) else {
                Issue.record("Expected timeline")
                return
            }
            #expect(progress == 0.2)
            #expect(timecode == "00:00:30:00")
            #expect(markers.count == 6)
            #expect(subtitle == (chinese ? "24 帧/秒 · 长按松开切换标记" : "24 fps · hold and release to toggle marker"))
            guard case let .timeline(end, endTimecode, _, _, _)? = adapter.perform(.rotation(delta: 10000, velocity: 0), for: timeline) else {
                Issue.record("Expected clamped timeline")
                return
            }
            #expect(end == 1)
            #expect(endTimecode == "00:02:30:00")

            guard case let .playback(paused)? = adapter.perform(.click, for: playback) else {
                Issue.record("Expected playback HUD")
                return
            }
            #expect(!paused.isPlaying)
            #expect(paused.position == 97)
            guard case let .playback(playbackEnd)? = adapter.perform(.rotation(delta: 10000, velocity: 0), for: playback) else {
                Issue.record("Expected clamped playback HUD")
                return
            }
            #expect(playbackEnd.position == playbackEnd.duration)

            guard case let .mediaNotice(previous)? = adapter.perform(.rotation(delta: -1, velocity: 0), for: notices) else {
                Issue.record("Expected wrapping media notice")
                return
            }
            #expect(previous == .unavailable)
            guard case let .mediaNotice(first)? = adapter.perform(.click, for: notices) else {
                Issue.record("Expected next media notice")
                return
            }
            #expect(first == .needsAccess)
        }

        @Test func symbolReadoutAndCompositeBrushExposeTheirVariants() throws {
            let adapter = HUDTestAdapter()
            let transport = try action("transport", in: adapter)
            let readout = try action("readout", in: adapter)
            let brush = try action("brush", in: adapter)

            guard case let .symbol(previous, previousLabel)? = adapter.perform(.rotation(delta: -1, velocity: 0), for: transport) else {
                Issue.record("Expected symbolic transport feedback")
                return
            }
            #expect(previous == .backwardEndFill)
            #expect(previousLabel == (chinese ? "上一首" : "Previous track"))

            guard case let .readout(multiplier, subtitle, _)? = adapter.perform(.click, for: readout) else {
                Issue.record("Expected alternate readout")
                return
            }
            #expect(multiplier == "1.25×")
            #expect(subtitle == (chinese ? "画布缩放" : "Canvas zoom"))

            guard case let .gauge(size)? = adapter.perform(.rotation(delta: 8, velocity: 0), for: brush) else {
                Issue.record("Expected brush-size gauge")
                return
            }
            #expect(size.label == (chinese ? "笔刷大小" : "Brush size"))
            let number = 34.0.formatted(.number.precision(.fractionLength(1)))
            #expect(size.readout == (chinese ? "\(number) 像素" : "\(number) px"))
            guard case let .gauge(opacity)? = adapter.perform(.pressRotation(delta: -36, velocity: 0), for: brush) else {
                Issue.record("Expected brush-opacity gauge")
                return
            }
            #expect(opacity.label == (chinese ? "笔刷不透明度" : "Brush opacity"))
            #expect(opacity.readout == "68%")
            guard case let .selector(tools, selected)? = adapter.perform(.click, for: brush) else {
                Issue.record("Expected brush tool selector")
                return
            }
            #expect(tools.count == 3 && selected == 1)
            guard case let .color(color)? = adapter.perform(.doubleClick, for: brush) else {
                Issue.record("Expected brush color")
                return
            }
            #expect(color.original != nil)
        }

        @Test func rejectsActionsFromOtherAdapterInstances() throws {
            let first = HUDTestAdapter()
            let second = HUDTestAdapter()
            let foreign = try action("volume", in: second)
            #expect(first.perform(.click, for: foreign) == nil)
        }

        private func isDetent(_ output: HUDTestAdapter.Output?) -> Bool {
            guard let output else { return false }
            if case .detent = output.haptic { return true }
            return false
        }

        private func action(_ id: String, in adapter: HUDTestAdapter) throws -> DialAction {
            try #require(adapter.actions.first { action in
                guard case let .adapter(configuration) = action.kind else { return false }
                return configuration.actionID == id
            })
        }

        private func configuration(_ action: DialAction) throws -> DialAction.AdapterConfiguration {
            guard case let .adapter(configuration) = action.kind else {
                throw TestError.notAdapter
            }
            return configuration
        }

        private enum TestError: Error {
            case notAdapter
        }
    }
#endif
