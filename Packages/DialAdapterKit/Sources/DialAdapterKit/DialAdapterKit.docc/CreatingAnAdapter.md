# Creating an Adapter

Generate, run, and rename the Counter template without breaking extension discovery or saved actions.

## Run the template

The template is an XcodeGen project, not a checked-in Xcode project or workspace. From the repository root:

```sh
cd Templates/Adapter
xcodegen generate
open DialCounterAdapter.xcodeproj
```

Select a development Team for both the `DialCounterAdapter` app target and the `CounterAdapterExtension` extension target, then run the `DialCounterAdapter` scheme. In Dial, open **Settings > Adapters**, choose **Manage Adapters**, and enable **Dial for Counter**. Add **Counter Value** from **Settings > Actions**.

The sample has no target-application dependency. Turning the dial changes the counter by the configured increment, clicking resets it, and ``DialAdapterOutput`` supplies a readout. Change **Increment** in the action's adapter settings to verify that ``DialAdapterSession/configuration`` reaches the handler.

To start a real adapter, copy the entire directory before renaming it. Keep the copy at the same repository depth, for example under `Adapters`, so this package reference remains valid:

```yaml
packages:
  DialAdapterKit:
    path: ../../Packages/DialAdapterKit
```

If the project moves elsewhere, update both this path and `../../../../Packages/DialAdapterKit` in `Packages/CounterAdapterCore/Package.swift`. Regenerate the project with `xcodegen generate` after editing `project.yml`. The template ignores generated projects; keep durable build settings in the specification.

## Keep the extension entry point

The extension implements `AppExtension`, accepts the XPC connection with ``DialAdapterService/accept(_:handler:)``, and binds to Dial's extension point on macOS 26 and later:

```swift
private struct CounterConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        DialAdapterService.accept(
            connection,
            handler: CounterAdapterHandler()
        )
    }
}

@available(macOS 26, *)
@AppExtensionPoint.Bind
var boundExtensionPoint: AppExtensionPoint {
    AppExtensionPoint.Identifier(host: "d.iota.Dial", name: "adapter")
}
```

Keep `EX_ENABLE_EXTENSION_POINT_GENERATION: YES` on the extension target. The host and point names form the fixed identifier `d.iota.Dial.adapter`; they identify Dial's contract and must not be renamed for an individual adapter.

## Rename the template

Use one product word consistently. The Counter template demonstrates the convention:

| Role | Counter value | Convention |
| --- | --- | --- |
| Project and scheme | `DialCounterAdapter` | `Dial<Product>Adapter` |
| App target | `DialCounterAdapter` | Same as the scheme |
| Extension target and Swift entry type | `CounterAdapterExtension` | `<Product>AdapterExtension` |
| App and extension display name | `Dial for Counter` | `Dial for <Product>` for third-party adapters |
| App bundle identifier | `com.example.Dial.CounterAdapter` | Your reverse-DNS prefix plus `Dial.<Product>Adapter` |
| Metadata identifier | `com.example.Dial.CounterAdapter` | Match the app identifier and keep it stable |
| Extension bundle identifier | `com.example.Dial.CounterAdapter.Extension` | App identifier plus `.Extension` |
| Metadata name | `Counter` | Short adapter name |
| Action identifier | `counter.value` | Stable, namespaced machine identifier |
| Setting identifier | `increment` | Stable, unlocalized machine identifier |

When renaming:

1. Rename the project, scheme, app target, extension target, shared package, source directories, Swift types, and imports together.
2. Set `INFOPLIST_KEY_CFBundleDisplayName` on both targets to `Dial for <Product>`. Dial gets its provider name from the extension’s localized display name. Keep the project, scheme, app target and `PRODUCT_MODULE_NAME` in the `Dial<Product>Adapter` form. Do not derive registration names or identifiers from the display name. For example, **Dial for DaVinci Resolve** uses `DialResolveAdapter` and `ResolveAdapterExtension`. The official general-purpose collection **The Phonebook** uses `DialCommonAdapter` and `CommonAdapterExtension`.
3. Replace both `com.example` bundle identifiers before distribution. They must be unique in the signing account.
4. Set the same signing Team for the containing app and embedded extension. The template intentionally does not commit a `DEVELOPMENT_TEAM`.
5. Keep the extension embedded by the app target, keep its product type `com.apple.product-type.extensionkit-extension`, and keep `SKIP_INSTALL: YES` on the extension.
6. Make ``DialAdapterMetadata/identifier`` match the app bundle identifier. Keep the metadata identifier, extension bundle identifier, and every ``DialAdapterAction/id`` stable after release because Dial uses all three to reconnect saved actions.
7. Keep the fixed extension point unchanged. Rename the extension type and target, not `d.iota.Dial.adapter`.
8. Update the marketing version and ``DialAdapterMetadata/version`` together.
9. Keep the extension sandboxed and add only the entitlements its integration needs. Sign both products with profiles that cover their final identifiers.

Renaming an identifier during development creates a new extension or action identity. Disable or remove the old app and add the renamed action again in Dial rather than expecting an existing saved action to migrate.

## Describe actions and compatibility

Return ``DialAdapterMetadata`` for the metadata request. Metadata needs at least one ``DialAdapterAction`` to expose actions in Dial. Each action needs a stable identifier, localized name, and SFSafeSymbols symbol. Tool actions also need one or more uniquely identified ``DialActionInputDescription`` values that tell people exactly what turning, clicking, pressing, or press-turning does.

Create one-shot actions with ``DialAdapterAction/command(id:name:symbol:description:configuration:commandDismissal:)``. Commands do not open a tool session or require input descriptions and rotation details. The default dismissal closes the menu after a successful command; pass ``DialAdapterCommandDismissal/keepOpen`` for commands people commonly repeat. Handle ``DialAdapterRequest/executeCommand(_:)`` using its session-shaped target and normalized configuration payload without replacing any active tool session.

Set `developer` to the person or organization that publishes the adapter. Dial shows this optional credit in adapter details alongside the version, description, supported applications and actions. It is not a code signing identity.

Use ``DialAdapterApplicationCompatibility/whitelist(_:)`` for actions intended only for known bundle identifiers. Use ``DialAdapterApplicationCompatibility/blacklist(_:)`` with an empty list for actions, such as Counter, that work in every application. Dial uses this as the default action availability, but people can override compatibility in action settings. The handler must still validate each incoming session rather than treating metadata as authorization.

Choose a rotation mode based on the operation:

- ``DialAdapterRotationMode/continuous`` forwards responsive rotation values.
- ``DialAdapterRotationMode/stepped`` converts rotation into integral step deltas in the host.
- ``DialAdapterRotationMode/coalesced`` keeps continuous behavior while merging queued, same-direction rotation events.

For a tool action, describe a stationary hold operation with `.click`. The host sends it on release. Taps and double taps are reserved for tool selection and the menu. ``DialClickPolicy`` remains in the wire format for compatibility; it no longer changes physical gesture recognition. Do not require double-click events. One-shot command actions use the command factory instead of a click input description.

## Add settings and localization

Define settings globally in ``DialAdapterMetadata/configuration`` or for one action in ``DialAdapterAction/configuration``. Dial renders ``DialAdapterConfigurationField/Kind`` as a toggle, number slider, choice picker, or text field. At session start it combines global fields with action fields, applies defaults, clamps and step-normalizes numbers, rejects values of the wrong type, and sends the normalized ``DialAdapterConfigurationValue`` dictionary.

Field identifiers must be nonempty and unique across the effective global and action fields. Don't rely on invalid or duplicate fields: Dial filters them, with a global field taking precedence over a same-ID action field. Keep choice options stable across languages. Pass `choiceLabels` keyed by those values, for example `["fine": String(localized: "Fine", bundle: .module)]`. Dial displays the original value for options without a label.

Put shared-package strings in its `Resources/Localizable.xcstrings` and use the package bundle explicitly:

```swift
String(localized: "Increment", bundle: .module)
```

Keep container-app strings in that target's `Localizable.xcstrings`. Update `CFBundleDisplayName` in **both** `InfoPlist.xcstrings` catalogs when renaming the template. Localize metadata names, descriptions, input titles, input explanations, setting labels, output readouts, and failure messages. Never localize bundle identifiers, metadata/action/field identifiers, failure codes, or choice values.
