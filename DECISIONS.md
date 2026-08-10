# Dial Decisions

## 2026-08-07 — Application foundation

- Dial is a macOS 15+ menu-bar application built with Swift 6.2 and SwiftUI.
- The settings window uses Luminare through an explicit AppKit window manager, following the application shape used by Loop.
- Typed preferences use Defaults. Login-item behavior uses LaunchAtLogin-Modern. SF Symbols use SFSafeSymbols.
- Surface Dial access stays in the host app and uses native IOKit HID APIs. App extensions never receive raw device access.
- Application-specific integrations use a non-UI ExtensionFoundation extension point and out-of-process XPC communication.
- Resolve is the first external adapter. Krita follows after the adapter protocol is proven.
- Private APIs are limited to optional window presentation. They are dynamically resolved and always have public fallbacks.
- Source is organized by feature. SwiftFormat is required before validation and commits.

## 2026-08-07 — Compatibility

- The minimum deployment is macOS 15.0 so development builds run on the current workstation.
- macOS 26 APIs are adopted behind availability checks. The adapter host uses legacy ExtensionFoundation discovery before macOS 26 and AppExtensionPoint monitoring on macOS 26 and later.
- Luminare tracks its main branch during active development and will be pinned to a tested revision for release builds.

## 2026-08-07 — Licensing boundary

- NNN-Studio/Dial and MacDial are MIT-licensed protocol references.
- Luminare is consumed as a BSD-3-Clause package.
- Loop is GPLv3 and is used only as an architectural and visual reference; its implementation is not copied.

## 2026-08-07 — HID ownership

- The host opens only Surface Dial vendor/product `0x045E/0x091B` through `IOHIDManager` with `kIOHIDOptionsTypeSeizeDevice`.
- Matching, removal, timestamped report delivery, feature reports, and cancellation share one serial dispatch queue. There is no reconnect polling thread.
- Reconnect cancels the current manager and waits for its cancel handler before creating the replacement. Manager identity checks prevent stale callbacks from clearing a new session.
- IOHID callbacks are parsed using the callback's report ID and signed 16-bit rotation payload. Malformed or unrelated reports are ignored and never promoted to connection failures.

## 2026-08-07 — Gestures and system actions

- A short press is deferred until the double-press interval expires. A second press cancels the pending single action instead of executing and undoing it.
- Rotation while pressed cancels long-press menu activation. Holding without rotation opens the menu; release commits its selection.
- While the menu is active, raw physical degrees accumulate until crossing `360 / actionCount`; only then does selection advance and haptics fire.
- Dial-menu sensitivity scales physical degrees into virtual menu degrees (`virtual = physical × sensitivity`). Action execution instead uses each action's `0.1...10.0` sensitivity with fractional carry, so stepped and continuous actions share deterministic scaling.
- Global direction is applied at device ingress. The Actions-scope and per-action reverse toggles then compose by parity for action execution without changing menu navigation. Action haptics require both the global and per-action toggles.
- Defaults stores stable action IDs and typed action values. Frontmost application assignments resolve to those IDs and fall back to the global action order. Each action also carries a provider compatibility default plus an optional user blacklist/whitelist override; the router excludes incompatible actions.
- Only the host synthesizes system input. Future adapters request bounded host actions rather than receiving Accessibility or raw HID access.

## 2026-08-07 — Settings and dial menu

- The settings window is an explicit `LuminareWindow` with Loop's 230/390/520-point sidebar, pane, and inspector columns at 620 points high.
- The inspector and floating panel render the same `DialMenuView`; removing the inspector removes its 520-point column so Luminare animates the window to its smaller content size.
- The production menu uses an exactly 100-point circular, click-through `NSPanel` on all Spaces. Public AppKit controls focus, positioning, and visibility; optional private visual effects remain isolated for a later pass.

## 2026-08-07 — Adapter extension contract

- Adapters are ExtensionKit generic non-UI extensions using product type `com.apple.product-type.extensionkit-extension`; legacy app-extension targets are not compatible with ExtensionFoundation discovery.
- The host defines the external `d.iota.Dial.adapter` extension point and discovers adapters with the macOS 15 identity sequence or the macOS 26 monitor.
- Extensions run sandboxed and exchange versioned binary property-list messages through one `NSXPCConnection` interface from `DialAdapterKit`.
- The host owns process lifetime and invalidation. Extension metadata and actions are negotiated before a session begins.
- Adapter actions declare either general availability or a default application whitelist. The Add picker groups unconfigured actions by provider, with Builtin first and adapter providers sorted by name.

## 2026-08-07 — DaVinci Resolve adapter

- The Resolve integration is a standalone containing app with a sandboxed ExtensionKit extension. It is not linked into Dial.
- The extension owns a persistent Python subprocess because Blackmagic exposes its supported scripting API through Python or Lua, not Swift.
- Swift owns SMPTE and drop-frame conversion. Python is limited to connecting to Resolve and calling documented timeline methods.
- Timeline frames and seconds use `GetCurrentTimecode` and `SetCurrentTimecode`; edit points, play/pause, and shuttle return bounded host key actions.
- The installed Resolve instance currently rejects external scripting despite running with a timeline open, so live timecode mutation cannot be accepted on this machine until Resolve scripting is available.

## 2026-08-07 — Failure boundaries

- XPC and Resolve bridge requests fail after three seconds rather than holding the dial pipeline indefinitely.
- Accessibility permission is requested only from an explicit user action. Diagnostics expose permission, device, frontmost application, report, and adapter state.
- SkyLight background blur is optional, resolved with `dlopen` and `dlsym`, and has no role in device or action behavior.
- External adapters require approval through the system `EXAppExtensionBrowserViewController`; Dial does not emulate extension enablement.

## 2026-08-08 — Localization

- User-facing SwiftUI literals remain localizable resources. Computed or returned static strings use TranslateKit's `#tk` macro so they receive semantic localization keys.
- Identifiers such as SF Symbol names, bundle identifiers, adapter IDs, and protocol values remain nonlocalized.

## 2026-08-08 — Dial HUD fidelity

- The HUD follows the original NNN-Studio Dial structure: a 100-point circular HUD material, accent-colored selection ring segment, two quinary circle strokes, configurable inner inset, and a 10-point shadow.
- Menu selection uses an unbounded integer position. Crossing the final item advances to the next angle instead of interpolating backward through zero.

## 2026-08-08 — Permission and About UI

- Accessibility state is read with `AXIsProcessTrusted`, refreshed after the system accessibility notification, and refreshed again whenever Dial becomes active.
- The permission row follows Loop's disabled-after-grant Luminare button pattern with a green seal.
- About follows Loop's hover banner: app icon left, slogan under the name, animated transition to version on hover, and a copy button shown only while hovering. It also provides update, project, issue, and Luminare acknowledgement controls.
