# Dial Design Decisions

See the [README](README.md) for setup and controls.

## Distribution

Only Release merges `Config/Updates.plist`, which pins Dial’s `SPARKLE_PUBLIC_ED_KEY` and the latest stable GitHub release’s `appcast.xml`. Start Sparkle on a manual check, never at login. Debug builds and missing feeds (HTTP 404) open [Dial releases](https://github.com/deltaiota/Dial/releases); Sparkle handles other errors and verifies the feed and archive before extraction.

Increment `CURRENT_PROJECT_VERSION` on every release. Use Sparkle’s `generate_appcast` with Dial’s signing key and a tag-specific `--download-url-prefix` for the final archive. Attach both the signed `appcast.xml` and the unchanged archive to the same stable release. Never commit the private key or edit the feed after signing.

## One Process Owns the Dial

The host opens only the Surface Dial (`045E:091B`) with exclusive access through `IOHIDManager`. Extensions receive gestures, not device handles. The host also owns Accessibility permission and sends system input on behalf of adapters.

A second interactive launch must wait for the previous instance to quit before claiming the device. Hosted tests do not start the driver or write to the user's action preferences.

[Device management](Dial/Device/HIDDeviceManager.swift) orders matching, removal, timestamped reports and cancellation on one serial queue. Feature and feedback writes complete asynchronously so Bluetooth latency never blocks report handling. A reconnect waits for cancellation and ignores stale completions. A failed input stream can reopen once until a valid report arrives; an idle dial alone is not a failed connection.

The Surface Dial’s [continuous waveform](https://www.usb.org/sites/default/files/hutrr63b_-_haptics_page_redline_0.pdf) has a five-second cutoff. Renew it only on fresh rotation while scrolling, not from an independent timer. Stop on momentum end or cancellation. Discrete clicks never accumulate behind a write.

The [report parser](Dial/Device/SurfaceDialReportParser.swift) uses the callback’s report ID and signed 16-bit rotation data. Backlogged reports update the physical meter but do not replay old gestures. A stationary BLE press sends zeroes at 20 Hz. If those reports disappear for half a second, cancel the gesture without committing it and reopen the input stream. Fast sweeps keep the ring moving but skip closely spaced haptic pulses.

A rotation-rate burst of zeroes can outlast a turn or end in silence. Schedule a single resolution reset even if no more reports arrive, and cancel it on fresh motion. If a pressed sweep has already stalled and resumed, guard its release the same way. If only button reports remain, two separate one-second holds within a minute without any angle can rearm the encoder once. Silence alone never triggers a write. A successful write is not proof of motion; only a nonzero delta enables another recovery.

The Surface Dial reports relative motion, not absolute position. On this BLE device the HCI and HID totals agreed even on a fast physical turn that reported only 267° at 360 units/turn. The [3600-unit smooth mode](https://github.com/torvalds/linux/blob/master/samples/hid/hid_surface_dial.c) lost more angle at speed. Never estimate missing motion from the number of packets.

[Resolution policy](Dial/Device/HIDResolutionPolicy.swift) uses 360 units/turn normally. Only a live menu sweep can request 180. Measure signed displacement over at least 90 ms (160°/s to enter), then total travel over at least 210 ms (75°/s to leave). This avoids treating one Bluetooth batch as a flick or a quick reversal as a stop. A 180 ms pause, menu exit or cancellation restores 360. Apply the scale on write completion, not on request. Reports carry no scale marker, so a packet in flight at the switch can still be ambiguous. Reconcile only the latest target, never queue a sequence of shifts.

The physical meter and menu accumulate tenths of a degree. Adapter gestures accumulate whole degrees without rounding individual reports. Keep software detents independent of hardware precision. Automatic clicks have no programmable phase for a partially completed step, and the menu’s sensitivity can produce a fractional step count per turn. Never combine hardware clicks with software pulses.

On the 045E:091B BLE Dial, Feature 1 accepts separate resolution and [automatic waveform](https://learn.microsoft.com/en-us/windows-hardware/design/component-guidelines/radial-controller-feature-reports) fields. With 12 units and auto-click (ordinal 3), a physical turn produced 12 tactile clicks and twelve one-unit motion reports, with no intervening angles. A readback at 3600 with auto-click is not proof of useful tactile spacing. Keep automatic feedback off in normal use. A pressed sweep can also return a high-rate zero tail without any manual feedback writes.

Treat `Digitizer/Touch` as a raw bit, independent of the button. It changes off-screen; the BLE descriptor declares X and Y maxima of zero and the observed position bytes are constant. Do not infer hand presence, screen contact, a gesture boundary or a control target from it.

## Distinguish Clicks, Holds and Turns

[Gesture recognition](Dial/Gestures/DialGestureRecognizer.swift) belongs to the host. A tap opens the hands-free menu after the double-tap interval, or on the first intentional turn, which counts toward navigation. A second tap switches back on release without opening the menu. Turning on the second press instead uses the original tool’s pressed controls.

A stationary hold arms the action’s click; only release commits it. Motion beyond the click tolerance cancels the armed click, even after the hold threshold. An assigned secondary receives plain rotation, never its own pressed gesture or another secondary. Otherwise the primary gets its normal pressed turn. Keep the adapter event format stable. Existing double-click bindings remain stored but the physical double click belongs to the host.

The menu always lists all available tools. Turn freely to browse, tap to select immediately, or hold until the close cue and release to dismiss. Pressed movement suppresses a short tap but never cancels a hold to dismiss. Sensitivity scales the physical angle before comparing with `360° / min(action count, 8)`. Keep unused angle between reports and an unbounded ring position for seamless wraparound.

Estimate rotation speed from HID timestamps, not the spacing between callbacks in a Bluetooth batch. Only the start of a free turn waits for a possible click. Continuous scrolling carries fractional pixels between frames and discards them on reversal or axis changes.

During a run, keep one previous tool ID per app, separate from Debug Actions. Only committing a different tool changes the pair. Browsing, dismissal, commands and secondary controls do not affect it. Show the new tool immediately after a double tap. Keep the highlighted item visible during menu exit.

### Debug prototype: instant commands

With Debug Actions enabled, Undo and Save simulate menu-only commands without sending external input. Undo keeps the menu open for repeat taps; Save closes it. Neither replaces the current tool or enters tool history. Adapter commands use `executeCommand` without replacing the current tool session. Keep one ring and readout alive across tool, center button and full button states so switching materials never resets the current rotation.

## Replay Input Without a Dial

Debug recordings store framed HID bytes and relative microseconds, not gestures. A replay uses the same parser, direction settings and recognizer on a separate input source so it never changes the physical report. The inspector isolates playback from live input. Only an explicit **Run Actions** sends recognized gestures to the real router; the command line is recognition-only. This tests gesture timing but not device discovery, Bluetooth or the feel of haptics.

Debug Dial can opt into a single local simulator connection instead of opening Bluetooth hardware. The same-user Unix socket carries framed input and returns the actual configuration and gated haptic reports. Disconnect and playback cancellation cancel the gesture rather than manufacturing a release. The floating panel leaves the target app in the foreground. No Virtual HID entitlement is needed for IPC.

## Route Actions by Application

[The router](Dial/Actions/ActionRouter.swift) looks up stable action IDs for the frontmost app, falling back to the global order. Provider defaults and user overrides determine which actions are compatible. A rename or reorder must not break an assignment.

Applications share the global list until given a profile, an independent copy including disabled actions and their settings. An empty profile deliberately enables nothing. Each application remembers its own last committed action, even without a profile. A temporary fallback never overwrites that choice. During menu selection or an Applications turn, keep the original context until commit, release or idle, then switch silently to the latest foreground application.

### Interaction contract

The profile answers **what is available**, the user chooses **what to do**, and each turn binds **one target**. A menu is a snapshot: highlight is provisional until confirmation, cancellation restores the original selection, and pending profile changes wait. During an ordinary turn, a foreground change cancels output and discards the remaining rotation until idle or a new press. Applications is the exception because changing focus is its purpose.

Adaptive actions must be explicit, stable menu items, not automatic routing rules:

- A fixed action ignores pointer, pen and tool changes. Hover must never select, reorder or insert an action.
- **Adjust Under Cursor** resolves a compatible control under the pointer at the start of the turn. Leaving the control does not retarget the turn. Moving the HUD does not change what it controls.
- **Contextual Tool** resolves the selected app tool or parameter through the adapter at the start of the turn, not by pointer proximity. Show the resolved target in the HUD. If no safe target exists or it disappears, stop without falling through to a different command. Resolve again on the next turn.

Start with explicit shortcuts, per-action detents and proportional brush adjustment. Pointer adjustment needs writable accessibility controls; contextual tools need adapter-reported state and stable target identity. Resolve landmark feedback depends on real marker and cut positions, not estimated playhead data. Pen-relative placement is independent of target selection; in-stroke adjustment requires a live brush-engine parameter.

[Action input](Dial/Actions/ActionInputTransformer.swift) is separate from menu navigation. Continuous actions use sensitivity and carry fractional movement between reports. Stepped actions use detents per rotation. Reversing direction twice cancels out: the device setting applies first, then the Actions and individual action settings. The latter two don’t reverse the menu. Action feedback requires both the global and per-action haptic settings.

## Action HUD

[Brightness](Dial/Actions/System/BrightnessAdjustment.swift) snapshots the target at the first turn, not at HUD presentation. A named display is saved by UUID. Use native DisplayServices first, then [AppleSiliconDDC](https://github.com/waydabber/AppleSiliconDDC) (MIT, Istvan T.) for uniquely matched external monitors. Match the actual framebuffer path and product, never enumeration order. Query VCP 0x10 using two request cycles for panels that otherwise reply NULL. Coalesce hardware writes to the latest target while the HUD follows input; verify actual levels after idle. Never send a disconnected external display’s input to the built-in screen. All Displays applies relative changes, not a common absolute level.

Adjust Under Cursor pins both a hit and a miss until release, cancellation or the free-turn idle deadline; do not search neighboring controls.

Drive gauge visibility from live rotation, not just successful output updates. A missing readback is not a dismissal. [Volume](Dial/Actions/System/VolumeActionController.swift) serializes Core Audio calls off the main actor and folds a burst into one write per 1/60 s. Apply limits in input order so the first reverse tick immediately leaves a boundary. A real cancellation invalidates pending writes and late feedback.

Action HUD (heads-up display) shows feedback for the current action. Dial Menu selects an action. On timelines, the gap is the playhead; embedded dots prioritize the previous and next markers on each side.

The host draws action feedback and the menu on the same glass stage. Bounded values use an arc, cyclic detents use a single selected dot, and hue uses the full outer plate. Track the input directly rather than animating through intermediate values. A command symbol confirms what was sent, not an unverified player state. Adapter timecodes appear during the action; replies from a previous session cannot reopen the HUD.

In Debug, **Action HUD** in the Input Inspector previews the components with the slider, live reports or replay. **Compare** freezes the original color in a separate circle below the current one. Choose HSB, sRGB, CIE L*a*b* or XYZ and a channel to edit. Hue wraps; other channels stop at their limits. **Alpha** adds an opacity channel without resetting transparency when hidden. Previewing doesn't send commands; **Run Actions** still explicitly opts into real execution.

The menu and adapter selectors share one ring. One item has a 240° highlight with the gap at the bottom. Two to eight items divide the full circle equally. Nine to 24 show the selected item and three neighbors on either side, wrapping in both directions. One smaller, faded icon on each side frames the empty portal. It never takes an extra step to cross the portal.

**Sub-detent motion.** Between clicks, the moving layer of the ring or the highlighted dot follows the unused fraction of a step with diminishing gain. Pausing a free turn settles the visual offset without losing the physical remainder. Reduce Motion disables the pull. Only full steps reach actions. Never probe an adapter with a speculative edit to obtain an initial value. A fast sweep preserves every step but suppresses repeated detent pulses; confirmations and errors remain separate.

Use a selector for named choices. Unlabeled steps wrap on a full ring or stop at the ends of a 270° arc. The same arc shows a bounded position, elapsed progress or remaining progress without changing the reported value. A free rotation turns the scale around an upright symbol, with no implied bounds or count.

A changing readout should not move its subtitle or grow and shrink with each turn. Each line reserves a fixed height and fits its widest localized sample or observed value for the lifetime of the HUD.

## First Run

Onboarding should use the actual permission and setup tasks as temporary menu items, not demonstration tools. Turning previews each task in the HUD; confirmation opens the corresponding system prompt or setting, and returning rechecks actual authorization. The final one-shot “Get Started” command exits onboarding without changing the user's tool history. Keep skip and non-hardware controls available. Do not dispatch ordinary actions during setup.

Setup captures reports before gesture recognition. Use integer tenths for navigation and fine sensitivity edits, cancel pending presses on disconnect or delayed input, and never persist setup actions. Login launches and existing users bypass automatic setup.

The four products share one workspace lock and signing team, not a latest-release pointer. Only Dial publishes to latest. Each adapter handles its own explicit update request and signed feed. Release build numbers offset the marketing major by two so a 0.x release upgrades development build 1.

## Adapter Catalog

`Dial/Resources/AdapterCatalog.json` ships offline and can be refreshed explicitly from the same path on `main`. Publish an adapter release with `--latest=false`, then add `"release": {"version": "0.1.0", "asset": "Phonebook.zip"}` using its actual version and ZIP filename. Tags are `phonebook-v…`, `krita-v…`, or `resolve-v…`. Omit `release` until an artifact exists. Only matching protocols and supported macOS versions may be recommended. The catalog cannot supply arbitrary download hosts or install paths. The in-app installer accepts only same-team signed official containers and their extensions; external adapters remain discoverable through ExtensionKit.

Keep installed containers, active extensions, successful negotiation and external bridge readiness separate. An inactive extension is not necessarily disabled. Bridge setup links do not assert connectivity.

## Isolate Adapters from the Host

Each adapter is a sandboxed, non-UI ExtensionKit extension in its own containing app. Use the `com.apple.product-type.extensionkit-extension` target type; legacy app-extension targets don’t participate in this discovery path. The user approves adapters in the system extension browser.

[Discovery](Dial/Adapters/AdapterRegistry.swift) uses `AppExtensionIdentity` on macOS 15 and the `AppExtensionPoint` monitor on macOS 26 and later. Both look for `d.iota.Dial.adapter`. If the system reports multiple enabled copies of a bundle, only process launch can fall through to another copy. The host negotiates metadata and actions before starting a session and never retries an input sent over XPC.

[DialAdapterKit](Packages/DialAdapterKit/) defines the versioned binary property-list messages sent over XPC. The transport times out after three seconds so an unavailable app can’t hold up input indefinitely.

Adapters can request continuous input, explicitly opt into coalescing adjacent same-direction turns, or use host detents. A click, press change or reversal separates turns. Connection loss ends the session rather than retrying a possibly applied edit. New sessions negotiate again. Per-action settings override the shared defaults after validation against the installed schema.

Third-party adapters display **Dial for <Product>**. Keep the `Dial<Product>Adapter` scheme and module, the registered bundle IDs and the short metadata name independent of that label. **The Phonebook** (`DialCommonAdapter`) groups optional general actions. The standalone Counter template remains an SDK example, not a dependency of the official extension.

An adapter shortcut belongs to the foreground process that began its session. Undo and Redo follow the keyboard path exclusively: an editor can handle ⌘Z and ⇧⌘Z independently of its application menu. Dispatch one key pair per physical step, in order, without switching to AXPress or changing global modifier state. Drop delayed edits and stop on focus change. The HUD reports the command sent, not the contents of the editor’s undo stack. Other chords target the session process directly.

### Krita Bridge

Contextual Tool is opt-in. Each supported Krita tool declares rotation and held rotation as ordinary adapter choices, with fine adjustment relative to the normal mapping. A mapping requires a compatible bridge; never silently substitute a default. Krita resolves the checked toolbox button and active view on the first rotation. A turn token binds subsequent writes to that target, even when two different tools adjust the same parameter. A tool, brush preset or view change invalidates the binding. An unsupported target or an uncertain write ends adjustment for the turn. Never substitute the fixed brush action. Free rotation ends on idle; a held turn ends on release. Neither ends the longer adapter session.

Brush parameter selection belongs to the action session, not to saved settings. Switching parameters is read-only. A bipolar gauge shows a signed value relative to neutral. The adapter requests the neutral detent because it knows whether a sign change crossed zero or wrapped around the back of the dial.

Continuous color edits use the last canvas RGBA as a write precondition. Krita checks it on the UI thread before changing the color. If an eyedropper pick intervenes, rebase the turn once on the returned sample. A second conflict leaves the external pick untouched. Keep the unquantized edit separate so fine turns accumulate even on an 8-bit canvas.

The sandboxed extension uses a local-only connection to a Krita Python plugin. The plugin accepts only foreground color, brush parameters, canvas rotation, contextual adjustments, fixed tool-size actions and status. The target PID and turn token guard against sending input to the wrong instance or view; they are not authentication. Color conversion and channel adjustment live in DialAdapterKit. Dial draws the feedback, not the extension. A tool action without a reliable value returns a symbol rather than an invented size.

### Resolve Timeline

The standalone adapter starts Resolve Studio’s bundled interpreter on demand. The sandboxed extension never launches Python. One local worker serializes timecode reads and seeks, and exits when its parent closes the input pipe. The extension checks the foreground PID before each command. The bridge exposes no arbitrary scripting commands, but its loopback endpoint does not authenticate local callers.

Use integer frame offsets from the start timecode, not elapsed seconds. Only a confirmed seek triggers a detent. The timeline HUD receives normalized positions and preserves the editor’s timecode string. Marker sampling limits drawing cost, not navigation.

## Windows, Settings and Localization

- Dial stays a menu bar accessory even with settings open. Closing settings releases that window independently of the inspector and the nonactivating, click-through panel. The settings preview and the panel share `DialMenuView`.
- Keep the panel on its original display while it is visible. Use the visible desktop bounds, not the full screen, and re-evaluate placement when the desktop changes. A brightness HUD targets its display; moving the pointer does not redirect an active adjustment.
- Optional window effects are isolated in [WindowEffects.swift](Dial/Private%20APIs/WindowEffects.swift). Device handling, focus and actions must work without private APIs.
- Request Accessibility access only after a user action. Refresh authorization when macOS reports a change and when Dial becomes active.
- Use Defaults for typed preferences, LaunchAtLogin for the login item and SFSafeSymbols for symbol names. SwiftUI literals and TranslateKit’s `#tk` cover visible text. Never localize bundle IDs, adapter IDs, symbol names or protocol values.
- Ship English and Simplified Chinese (`zh-Hans`) through native string catalogs. Package-owned strings resolve in `Bundle.module`; each adapter supplies its own translated metadata. Refresh names and gesture descriptions for saved actions without changing user-defined shortcut names or choice values.

## Dependencies and References

The [project specification](project.yml) follows KrLite/Luminare’s `local` branch. Build from the workspace with `-onlyUsePackageVersionsFromResolvedFile` so every release uses the tested revision. Format Swift changes with SwiftFormat before validation.

Luminare is a BSD 3-Clause dependency. NNN-Studio/Dial and MacDial are MIT-licensed protocol references. Loop (GPLv3) informed the window layout and interaction design; its implementation is not included.
