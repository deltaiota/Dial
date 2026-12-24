# Events and Feedback

Handle the request lifecycle as actor-isolated state and return feedback that Dial can validate and present.

## Implement the lifecycle

A ``DialAdapterHandler`` is an `Actor`. Keep the current ``DialAdapterSession`` and any interaction state inside that actor. ``DialAdapterService`` decodes XPC messages, rejects a metadata request whose protocol version differs from ``DialAdapterKit/protocolVersion``, awaits the actor, and encodes its response.

Handle every ``DialAdapterRequest`` deliberately:

| Request | Expected response and behavior |
| --- | --- |
| ``DialAdapterRequest/metadata(protocolVersion:)`` | Return ``DialAdapterResponse/metadata(_:)``. When using ``DialAdapterService``, the handler only receives a compatible metadata request. |
| ``DialAdapterRequest/ping`` | Return ``DialAdapterResponse/pong`` without changing session state. |
| ``DialAdapterRequest/beginSession(_:)`` | Clear stale state, validate the target and action, save the session, then return ``DialAdapterResponse/acknowledged``. |
| ``DialAdapterRequest/executeCommand(_:)`` | Validate and execute the one-shot command. Return ``DialAdapterResponse/handled(_:)``, `acknowledged`, or a failure without replacing the active tool session. |
| ``DialAdapterRequest/handle(_:)`` | Require an active session. Return ``DialAdapterResponse/handled(_:)`` when there is output, or `acknowledged` when the event intentionally has no output. |
| ``DialAdapterRequest/endSession`` | Release target resources, clear all state, and acknowledge. Make repeated cleanup harmless. |

A session identifies the frontmost target when Dial starts a tool or executes a command: bundle identifier, process identifier, optional application version, action identifier, and normalized configuration. Validate the action ID and any target constraints in `beginSession` and `executeCommand`. If a target process is required, validate its PID again when communicating with it because processes and frontmost applications can change. Command execution is independent of the active tool session; do not install its payload as the current session or clear existing interaction state.

Dial awaits adapter operations in order for an active action. A handler actor also prevents data races, but actor methods are reentrant across `await`; don't leave partially updated state around an asynchronous target call. The extension can be terminated and recreated, so don't depend on process-global state for durable settings.

Changing actions or ending the active action sends `endSession`. Cancellation sends a ``DialAdapterEvent/cancelled(timestamp:)`` event first and then ends the session. Treat `cancelled` as a chance to undo or stop an in-progress operation, and still perform final cleanup on `endSession`. ``DialAdapterEvent/interactionEnded(timestamp:)`` ends the current physical gesture, not the adapter session; it is useful for committing a batch or stopping shuttle-like behavior.

## Interpret events

Dial sends `interactionEnded` after a pause in free rotation or on release of a held turn. A pause while the button is down does not end the turn. For contextual tools, resolve one target on the first rotation, verify it before every write, and stop if it changes. Resolve again only after the boundary. Keep longer-lived choices, such as the selected brush parameter, until the session ends.

``DialAdapterEvent/rotation(delta:velocity:isPressed:timestamp:)`` carries a signed delta, current velocity, whether the dial is held, and a monotonic uptime timestamp. Use the full delta rather than only its sign: stepped and coalesced delivery can produce magnitudes greater than one. Don't interpret the timestamp as wall-clock time.

The action's ``DialAdapterRotationMode`` changes host delivery:

- `continuous` sends transformed rotation as it becomes available.
- `stepped` accumulates physical rotation and emits integral step counts. Small movement may not emit an event.
- `coalesced` merges queued rotations only while their direction and pressed state match; the newest velocity and timestamp are retained.

A primary pressed turn receives ``DialAdapterEvent/pressingChanged(isPressed:followsClick:timestamp:)`` followed by rotation with `isPressed` set to `true`. `followsClick` indicates that a tap preceded the turn, bypassing the assigned secondary. A secondary receives ordinary rotation (`isPressed: false`), never nested press commands. A stationary hold delivers `.click` only on release. Taps and double taps belong to the host; the host does not use ``DialClickPolicy`` to defer adapter commands.

Use input descriptions that agree with the events the handler actually accepts. An unsupported event should normally be acknowledged without output; it shouldn't mutate state accidentally.

## Return typed feedback

Return ``DialAdapterResponse/handled(_:)`` with ``DialAdapterOutput`` for a successful, visible operation. Dial handles these fields independently:

- `hostAction` asks Dial to synthesize a ``DialAdapterHostAction`` outside the sandbox. For a stepped rotation requesting ⌘Z or ⇧⌘Z, Dial sends the shortcut once per step to the focused editor. Reaching the end of the editor’s history is a no-op; Dial cannot inspect the result.
- `haptic` requests `none`, `detent`, `confirmation`, or `error`. User and action haptic settings can suppress it, so never rely on haptics as the only confirmation.
- `feedback` selects a typed HUD presentation.
- When `feedback` is `nil`, a nonempty `displayValue` creates a readout and `displaySubtitle` supplies its secondary label.

Use `readoutSamples` when a gauge, timeline or plain readout switches between short and long strings. Supply representative values in the same locale and format as the visible text, including signs, units and the widest fractional part. Dial measures the first eight samples per line without showing or announcing them. It sizes each line independently, keeping the largest width seen while the HUD is visible even if you omit the samples. Extremely long text truncates at the minimum readable size.

```swift
let samples = DialAdapterOutput.ReadoutSamples(
    values: [String(localized: "Left 100%"), String(localized: "Center"), String(localized: "Right 100%")]
)
let output = DialAdapterOutput(
    displaySubtitle: String(localized: "Stereo pan"),
    readoutSamples: samples,
    feedback: .bipolar(progress: 0, value: String(localized: "Center"))
)
```

Typed ``DialAdapterFeedback`` has validation rules in the host:

| Feedback | Contract |
| --- | --- |
| `color(current:original:channel:)` | The selected channel must exist in the current color space. Use `original` for comparison feedback; use the alpha channel only when alpha is meaningful. |
| `gauge(progress:value:)` | Highlight from zero to `progress` on a 270° arc. Supply `0...1` and a nonempty readout. |
| `remaining(progress:value:)` | Highlight from `progress` to the end. Send the same position and readout as `gauge`, not their complements. |
| `position(progress:value:)` | Show only the current point on the arc. Supply `0...1` and a nonempty readout. |
| `rotation(degrees:)` | Send a finite, absolute angle, not a delta. Positive is clockwise from twelve o’clock. The ticks rotate around the action symbol without a numeric readout. |
| `bipolar(progress:value:)` | Use `-1...1` and a nonempty readout. Negative values extend left from the top tick; positive values extend right. |
| `steps(position:count:)` | `count` must be in `1...36`; `position` wraps modulo `count`, including negative positions. |
| `boundedSteps(position:count:)` | Distribute 1–36 dots along the same 270° arc. The zero-based position clamps to `0...(count - 1)`. A single dot is centered at the top. |
| `selector(items:selectedIndex:)` | Supply 1–24 ``DialAdapterChoice`` values with nonempty localized names and symbols, and a valid zero-based index. Send the complete list in logical order; Dial handles rotation direction and paging. |
| `timeline(progress:timecode:markers:)` | Supply a nonempty timecode, confirmed playhead progress and up to 96 optional marker positions. Normalize all positions to `0...1`. |
| `symbol` | Defaults to the action's symbol and name. For direction-specific feedback such as Undo and Redo, pass a localized ``DialAdapterChoice`` as `symbolOverride` on the output. |

Typed feedback takes precedence over `displayValue` for HUD selection. Invalid typed feedback produces no HUD, so normalize data before returning it. For operations without a suitable visualization, a localized readout is preferable to forcing a feedback type.

One item spans 240°. Two to eight share the ring equally. Longer lists show the selected item and its three neighbors on each side, wrapping across the ends. Smaller icons opposite the selection preview hidden choices. Do not reverse or paginate the list yourself. The adapter owns selection and wraparound. Dial displays the confirmed state without opening the action menu. Use `steps` or `boundedSteps` for unlabeled positions. Request `.detent` only when the confirmed position changes, not when pushing against a limit.

```swift
let tools = [
    DialAdapterChoice(name: String(localized: "Brush"), symbol: .paintbrushFill),
    DialAdapterChoice(name: String(localized: "Eraser"), symbol: .eraserFill)
]
let feedback = DialAdapterFeedback.selector(items: tools, selectedIndex: 1)
```

``DialAdapterOutput/Haptic`` is a request, while the verified value should come from the target operation's result. When integrating with another app, read back its resulting state when possible and display that value rather than echoing the requested delta.

For a group of parameters, keep the active parameter in the handler session. On click, read the next parameter without writing it. Set `displaySubtitle` to its localized name on both `gauge` and `bipolar` outputs. Use `displayValue` with no typed feedback for unbounded values like brush size.

```swift
let pan = DialAdapterOutput(
    displaySubtitle: String(localized: "Pan"),
    feedback: .bipolar(progress: -0.25, value: "−25%")
)
```

The handler decides when to request `.detent`: crossing or reaching neutral once is useful, but leaving zero or wrapping at the opposite end is not a second crossing.

### Show a timeline

Normalize against the **last addressable frame**, not the exclusive end. Subtract the start frame first, and use zero for a single frame. Read back the playhead after a seek. Preserve the editor’s exact timecode (including the drop-frame separator) and use `displaySubtitle` for the current marker name or frame rate. Action HUD places dots inside the arc and uses the gap as the playhead. It merges dense markers outward from that gap. When sampling more than 96 markers, keep the nearest previous and next markers, and use the full list for navigation.

```swift
let playhead = DialAdapterOutput(
    displaySubtitle: String(localized: "Intro"),
    feedback: .timeline(progress: 0.25, timecode: "01:01:00;02", markers: [0.25, 0.6])
)
```

## Report failures

Use ``DialAdapterResponse/failure(_:)`` with ``DialAdapterFailure`` for an operation the handler cannot complete. Give it a stable, unlocalized machine code, a concise localized message, and an accurate recoverability flag. The current host ends the active session and shows the message for any adapter failure; it doesn't promise an automatic retry based on `isRecoverable`.

Reserve failures for failed requests. Unsupported but valid events can be acknowledged. Don't hide target communication errors behind a plausible readout, and don't return an empty encoded response—``DialAdapterService`` already converts decode failures into a nonrecoverable `invalid-request` failure.

## Respect compatibility and isolation

``DialAdapterApplicationCompatibility`` controls the default application filtering shown by Dial, and users may override it per action. It is not a security boundary. Check the bundle identifier, PID, application version when relevant, and action ID at session start.

The extension runs separately from both Dial and its containing app. Keep target-integration code in the extension's shared core package, perform blocking I/O asynchronously, and grant the extension only required sandbox entitlements. Prefer typed requests and bounded operations when talking to a target bridge. Use ``DialAdapterHostAction`` only when the intended effect is a host-synthesized key chord or auxiliary key; return target-specific results from the adapter itself.
