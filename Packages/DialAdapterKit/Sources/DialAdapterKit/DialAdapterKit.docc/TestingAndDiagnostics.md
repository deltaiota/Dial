# Testing and Diagnostics

Test the actor without XPC, then diagnose discovery, identity, and feedback separately.

## Test the handler contract

Keep handler logic in a Swift package that depends on DialAdapterKit. Its tests can instantiate the actor and send ``DialAdapterRequest`` values directly, without launching Dial or an extension process. The Counter template includes this structure and can be tested independently:

```sh
cd Templates/Adapter/Packages/CounterAdapterCore
swift test
```

Cover complete request sequences rather than isolated helpers:

1. Request metadata and verify stable identifiers, localized user-facing text, compatibility, actions, and settings.
2. Begin a valid session with the action ID and typed configuration.
3. Send positive, negative, and multi-step rotations; verify the returned readout reflects the handler's resulting state.
4. Change the configured increment and verify the next session uses it.
5. Click to reset, then verify the readout.
6. Send `interactionEnded`, `cancelled`, and `endSession`; verify state is committed, reverted, or cleared according to the action's contract.
7. Exercise unknown actions, incompatible targets, malformed target details, wrong setting types, and target errors. Verify stable failure codes and recoverability.
8. Start a second session after cancellation and after normal ending to catch leaked actor state.

Use ``DialAdapterCodec`` round trips only when code outside ``DialAdapterService`` constructs protocol data. Most adapters should test the typed handler API and let the service own encoding.

For integrations with another application, inject the target transport into the handler. Use deterministic fakes to verify request ordering and readback values. Keep a small installed integration check for the real bridge, permissions, and signing; don't make package tests depend on another GUI app.

## Verify in Dial

After generating the Xcode project, select the same Team for the app and extension, run the containing app once, then enable it from **Dial > Settings > Adapters > Manage Adapters**. The Adapters page reports discovery and connection state; a ready row shows the extension's localized display name plus metadata version and action count.

Add the adapter action under **Settings > Actions**, make it current, and exercise every declared input. Verify:

- The action appears only for its default compatible applications, and a user compatibility override behaves as expected.
- Every field renders with the intended control, persists, restores its default, and arrives normalized in the next session.
- Continuous, stepped, or coalesced rotation matches the metadata declaration.
- Click timing matches the declared ``DialClickPolicy``.
- Readouts display the actual resulting value, typed feedback stays in its valid range, and haptics respect Dial's settings.
- Changing actions, cancelling, and ending interaction release target resources.

The Counter template is a useful isolation check because it needs no target app. If Counter works but a target integration does not, discovery, signing, XPC, and basic HUD feedback are already separated from the target bridge failure.

## Inspect discovery logs

From the Debug build products directory, run `Dial.app/Contents/MacOS/Dial --dial-adapters`. This negotiates metadata without connecting to a physical dial or invoking actions. For the unmodified template in English, look for `com.example.Dial.CounterAdapter.Extension: ready [counter.value: Counter Value]`. An empty list means no extensions were reported as enabled; it is not a successful Counter test.

Check the returned action names in each supported language. If the names fall back to English, check the package bundle inside the installed app’s `Contents/Extensions/*.appex/Contents/Resources`, not just the standalone bundle in the build products. Rebuild the container app and restart Dial to refresh the extension connection.

Dial logs extension discovery under subsystem `d.iota.Dial`, category `Adapters`. Stream those messages while enabling or relaunching an adapter:

```sh
log stream --level info \
  --predicate 'subsystem == "d.iota.Dial" AND category == "Adapters"'
```

A discovered extension then connects and must return ``DialAdapterResponse/metadata(_:)`` for the current ``DialAdapterKit/protocolVersion``. The Adapters row shows a connection failure message when that handshake fails.

## Diagnose common failures

### The adapter isn't listed

- Run the containing app so the embedded extension is installed.
- Confirm the extension is embedded in the app, has the ExtensionKit extension product type, and is enabled in **Manage Adapters**.
- Keep `EX_ENABLE_EXTENSION_POINT_GENERATION: YES` and the fixed `d.iota.Dial.adapter` host/point binding.
- Confirm the app and extension are signed by the same Team and both final bundle identifiers are provisioned and unique.
- Remove or disable older development copies that use a previous bundle identifier.

### The adapter is listed but not ready

- Use ``DialAdapterService`` to configure and resume the XPC connection.
- Return metadata, not an acknowledgement, for the metadata request.
- Build the extension and Dial against compatible DialAdapterKit protocol versions. The service rejects an exact version mismatch before calling the handler.
- Empty metadata can connect successfully but exposes no actions. Each tool action must have at least one uniquely identified input description; command actions created with `.command` do not need input descriptions.
- Read the failure shown in the Adapters row and the discovery log before changing signing or identifiers.

### An existing action says unavailable

Dial resolves a saved adapter action by extension bundle identifier, metadata identifier, and action identifier. If any one changed, remove and add the action again. For a stable release, restore the original machine identifiers and change only localized names.

The host also requires the selected action to exist in current metadata and a frontmost application with a bundle identifier. Validate the incoming ``DialAdapterSession`` in the handler and return a specific failure instead of accepting an unusable target.

### Settings don't reach the handler

Check that field IDs are unique, field definitions are valid, and the handler pattern-matches the correct ``DialAdapterConfigurationValue`` case. Dial substitutes defaults for absent or wrongly typed values and clamps and snaps numeric values, so inspect the normalized session dictionary rather than the raw saved preference.

### The operation runs but no HUD appears

`acknowledged` intentionally has no output. Return `handled` with a nonempty `displayValue`, or valid typed ``DialAdapterFeedback``. Gauges outside `0...1`, empty gauge values, step counts outside `1...36`, and color channels unavailable in the current color space are rejected for presentation. A user can disable haptics, so use visible feedback for values that need confirmation.

### The first event works and later events fail

Verify that `beginSession` saves only valid state, `cancelled` and `endSession` clear it safely, and a second session can begin after either path. Avoid fire-and-forget target requests: return only after the operation and any readback complete. If an actor method awaits target I/O, preserve invariants across actor reentrancy.
