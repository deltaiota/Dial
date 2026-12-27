# Dial

[简体中文](Docs/简体中文.md)

Dial is a macOS menu bar app for Microsoft Surface Dial. Turn the dial to scroll, adjust volume or brightness, control playback or switch apps. Optional adapters control Krita brushes and navigate DaVinci Resolve timelines.

Dial supports English and Simplified Chinese. To override your system language, add Dial in **System Settings → General → Language & Region → Applications**, choose a language, then reopen Dial. Standalone adapters use their own language settings.

In release builds, use **About → Check for Updates…** to check for signed updates. Dial does not check at login. Debug builds and builds without a published feed open [GitHub Releases](https://github.com/deltaiota/Dial/releases).

On first launch, turn to choose a setting and press to change it. Press again to finish adjusting sensitivity. Select **Start Using Dial** to return to normal input. Without a dial, use the arrow keys and Return. Reopen setup from **General → Open Setup…**.

For adapter updates, select an installed adapter and choose **Check for Updates…**. Each adapter checks its own feed and asks before installing.

## Run from Source

Use macOS 15 or later and Xcode with Swift 6.2 or later. Open [Dial.xcworkspace](Dial.xcworkspace/) for the host and optional adapters. Choose the **Dial** scheme, select **My Mac** and run. The host works without any adapters.

1. Pair the Surface Dial in **System Settings → Bluetooth**. In the menu bar, choose **Connect to Surface Dial** if it hasn’t connected automatically.
2. Open **Settings → Device**. Press and rotate the dial to check the button state and direction. If neither changes, choose **Reconnect**.
3. In **General → Permissions**, enable **System & App Protection Override** (**Accessibility** on macOS 26 and earlier) so Dial can send input to other apps.
4. Open **Actions** to add or reorder actions. Switch to the app you want to control: the available actions depend on the frontmost app.

Dial remembers the last action you selected in each app. To customize an app’s list, choose **Actions → Profile → Add Application…**. The new profile starts as a copy of **Global**. Changes to its order, enabled actions and individual action settings stay in that profile. Compatibility rules still apply. **Remove Profile…** returns the app to the global list. Use **Preview as** while editing Global to see an app’s effective menu without switching to it.

For a custom shortcut, choose **Actions → Add → Create Shortcut…**. Click the icon beside the name to change it. Record a chord normally or tap and release each modifier before the final key to avoid triggering a system shortcut. Tap a modifier again to remove it, or press Escape to cancel. Click an adapter in **Adapters** to see its actions and supported applications.

In action details, open the reset menu next to **Done**. **Reset Input** restores direction, sensitivity, haptics, inherited detents and the default pressed controls for this action in the current profile. **Reset Settings** restores the target display, player or adapter options where available. Neither changes shortcuts or application rules. Reset those rules separately under **Compatibility**.

## Choose an Action

Turn to use the selected action. Tap to open the menu. Start turning right away to browse without waiting for the double-tap interval. Double-tap outside the menu to swap the two most recently selected tools in the current app. With no previous tool available, nothing changes.

- **Hold and release** to run the action’s former click command. Turning before release cancels that command, even after the hold cue.
- **Hold and turn** uses the action’s original pressed controls unless you assign a **Secondary action** under **Input**. The secondary uses its own normal rotation and input settings. Release to return. If it’s unavailable, the original controls still work. To reach those controls directly, tap once, then press again and turn within the double-tap interval.
- **In the menu**, turn to browse all available actions and tap to select immediately. Hold and release to dismiss without selecting, or let the menu time out after ten seconds. Pressed turns do nothing in the menu.

If another app takes focus during a turn, pause briefly before turning to control it. Dial won’t send the rest of the turn to the new app. The Applications action intentionally keeps switching until you stop.

| Action | Turn | Hold and release |
| --- | --- | --- |
| Scroll | Scroll vertically, or hold and turn to scroll horizontally | Middle click |
| Volume | Adjust output volume | Mute or unmute |
| Brightness | Adjust display brightness | Toggle keyboard illumination |
| Adjust Under Cursor | Adjust the slider under the pointer | — |
| Media | Seek; hold and turn to skip tracks | Play or pause |
| Applications | Switch apps; hold and turn to use the app switcher | Next window in the current app |

Adjust hold time and double-tap interval in **General → Gesture Recognition**. Existing double-click shortcuts are preserved but inactive: the host reserves double taps for switching back.

Enable up to 24 actions. With more than eight, the ring shows seven full-size actions. Smaller icons preview the next actions without adding steps. The rotation setting applies to the menu, adapter selectors and color wheels. When the ring rotates, turn clockwise to bring the next item or a higher channel value to twelve o’clock.

**Brightness → Settings → Target Display** defaults to the screen under the pointer when you start turning. Choose the main display, built-in display, all displays or a specific connected display instead. All Displays adjusts each supported screen by the same amount until it reaches a limit. The HUD names the screen whose level it shows. Hold and turn for finer adjustments.

On Apple silicon, enable DDC/CI in an external monitor’s own settings. Adapters and docks must pass DDC through. If a selected monitor is disconnected or unreadable, Dial won’t redirect the turn to another screen.

For **Adjust Under Cursor**, point at a writable slider before turning. Pause briefly before targeting another slider. Hold and turn for finer adjustments.

## Install an Adapter

In **Adapters → Discover**, select a product. **Download** appears when the catalog lists a compatible release. Unzip it and use **Install from File…** with the signed `.app`, not the ZIP or `.appex`. Dial verifies both signatures and copies the app to `~/Applications` without replacing existing files. Open the app once, then enable its extension under **Installed → Manage Adapters**. Source builds must use the same Apple signing team for Dial, the container, and the extension to use the installer. Third-party adapters are installed separately.

The bundled catalog works offline. **Refresh Catalog** checks the official list for compatible downloads. Updates are not installed automatically. Replace the entire container app, never merge bundles. For Krita and Resolve, complete the bridge setup below.

## The Phonebook

Run **DialCommonAdapter** in the workspace. Enable **The Phonebook** under **Adapters → Manage Adapters** and add actions under **Actions**. Counter uses a configurable increment and keeps its value while the extension stays connected. Hold and release to reset it. Zoom, Undo / Redo, Switch Tabs and Page Up / Down use the frontmost app’s standard shortcuts and require **System & App Protection Override** for Dial (**Accessibility** on macOS 26 and earlier). No bridge is needed.

## Krita

Run the **DialKritaAdapter** scheme for **Dial for Krita**, save `DialKrita.zip`, then use **Tools → Scripts → Import Python Plugin** in Krita. Enable **Dial Bridge** and restart Krita. If needed, enable it in **Preferences → Python Plugin Manager**. Open a document and use **Test Connection** in the adapter app. In Dial, enable the extension under **Adapters → Manage Adapters** and add its actions under **Actions**.

- **Foreground Color**: turn to edit, hold and release to cycle channels, hold and turn for fine control. In the action’s **Settings**, choose HSB, sRGB, CIE L*a*b* or XYZ, original-color comparison and optional alpha. The bridge exchanges canvas RGBA; the working space does not change the document profile.
- **Contextual Tool**: in **Settings**, map rotation and held rotation separately for Freehand Brush, Dynamic Brush, Multibrush, Fill, Gradient and Zoom. Choose brush size, opacity, flow, canvas zoom or rotation. By default, holding fine-tunes the normal parameter. For example, assign size and opacity to the brush, or zoom and rotation to Zoom. Update Dial Bridge in Krita before using these mappings. Switching tools or views stops adjustment until you pause or release.
- **Current Tool Size**: use Krita’s native increase/decrease actions per detent. The HUD shows pixels only when the brush size actually changes.
- **Brush Size**: change the brush continuously, or hold and turn for tenths of a pixel. The HUD shows the value Krita reports.
- **Brush Parameters**: start with size, then hold and release to cycle through opacity, flow and size. Turn to adjust the selected parameter, or hold and turn for one-tenth speed. Switching parameters only reads their current values.
- **Canvas Rotation**: rotate the view without editing the image. Hold and turn for tenths of a degree. Hold and release to return to zero.

Use the same DialAdapterKit protocol version for Dial and its adapters (currently 11). Reimport the latest ZIP and restart Krita for the new actions. Dial Bridge listens on `127.0.0.1:49382` for a single Krita instance. Other local processes can also use the fixed color and tool operations. Disable the plugin and restart Krita to stop the listener.

## DaVinci Resolve Studio

1. Use Studio 21.1 or later in `/Applications/DaVinci Resolve`. Set **Preferences → System → General → External scripting** to **Local**, not Network. Open a timeline.
2. Run **DialResolveAdapter** and click **Start Bridge**. Use **Test Connection** to read the playhead without moving it. Keep the adapter window open. Closing it stops the local service.
3. In Dial, enable **Dial for DaVinci Resolve** under **Adapters → Manage Adapters**, then add **Timeline** under **Actions**. Use matching builds of Dial and the extension.

With Resolve in front, turn clockwise to advance or counterclockwise to go back. Set **Frames per step** from 1 to 120. Hold and turn to jump between timeline markers. Hold and release to show the current timecode. The ring shows relative progress and up to 96 ticks; navigation still uses every marker.

While running, the bridge accepts local requests on `127.0.0.1:49383`. Other local processes can also read position and marker information or move the playhead. Stop the bridge when not editing.

## Development

Start with the [Counter adapter template](Templates/Adapter/) and the [DialAdapterKit guide](Packages/DialAdapterKit/Sources/DialAdapterKit/DialAdapterKit.docc/). Run `cd Templates/Adapter && xcodegen generate`, then open `DialCounterAdapter.xcodeproj`. To browse the API and guides in Xcode, open `Packages/DialAdapterKit` and choose **Product → Build Documentation**.

In a Debug build, open **About → Dial Input Inspector**. Pick a sample or use **Record** and **Stop** with a real Dial. Release the button before stopping. **Save** and **Open** exchange JSON recordings; **Clear** clears the log only. **Replay** shows gestures without running actions. **Run Actions in 3s** gives you time to focus another app, then executes real actions with that app’s settings. Stop or close the inspector to cancel.

For a gesture-only run without a Dial, pass `--dial-replay` and `turn`, `previousAction`, `pressTurn`, `menu`, or a JSON path to `Dial.app/Contents/MacOS/Dial` (Debug). It prints gestures as JSON and exits. Each `frames` entry in a version 1 recording has an `offsetUS` from the first report and `bytes` including the HID report ID. Each frame records its own `unitsPerTurn`: normally 360, or 180 during a fast menu sweep. Omitting it means 360, as in this 45° counterclockwise turn:

```json
{"version":1,"frames":[{"offsetUS":0,"bytes":[1,0,211,255]}]}
```

To compare reporting rates, launch Debug Dial with `--dial-inspect-resolution 360` (120, 180, 360 or 3600 units per turn). It opens the inspector and verifies the device setting with automatic feedback off. Turn one full circle at each speed, pausing at least three seconds between turns. Compare `tenths` in the HID `Dial sample:` logs, not gesture counts. Relaunch without the flag to restore normal precision.

### Virtual Dial

1. In Debug Dial, turn on **About → Use Dial Simulator** or launch with `--dial-simulator`. This replaces physical input for this session. Simulator input runs real actions by default. Turn on **Use Debug Actions** to try the HUD with simulated or physical input without running commands. Open Input Inspector to observe gestures only.
2. Run `cd Tools/DialSimulator && xcodegen generate`, then run the **DialSimulator** scheme. No Virtual HID approval is needed. Drag around the rim or scroll to rotate. Click or hold the center; drag sideways while pressing to turn. Select a preset or open a recording and press **Play**. The haptic indicator shows the reports Dial sends back, not a physical vibration.
3. For automation, disconnect the panel first. Run `DialSimulator.app/Contents/MacOS/DialSimulator ipc pressTurn` with any preset or recording path. Switch off **Use Dial Simulator** to return to hardware.

Use `inspect recording.json` to see the original Touch bit and position bytes alongside rotation normalized to tenths of a degree. `analyze recording.json` summarizes motion segments offline: `tenths` is signed net movement, `travel` is total movement in tenths, and `touch` counts reports with the bit set, not finger taps. Debug Dial’s `Dial sample:` log in the HID category also counts feedback writes. Recordings contain input only.

The separate CoreHID commands (`send`, `verify`, `descriptor`) do not participate in IPC. Creating a system device still requires [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) authorization and signing with `DialSimulator.entitlements`.

### Tests

Run the Debug executable with `--dial-adapters` to list enabled extension identifiers, connection states, action IDs and localized names without opening the Dial or sending gestures.

Use **Product → Test** with the Dial scheme for host tests. Run the SDK, adapter and bridge tests separately:

```sh
swift test --package-path Packages/DialAdapterKit
swift test --package-path Adapters/Common/Packages/CommonAdapterCore
swift test --package-path Adapters/Krita/Packages/KritaAdapterCore
python3 -B -m unittest discover -s Adapters/Krita/Tests/Python
swift test --package-path Adapters/Resolve/Packages/ResolveAdapterCore
python3 -B -m unittest discover -s Adapters/Resolve/Tests/Python
```

See [Design decisions](DECISIONS.md) for device ownership, gesture handling and the adapter protocol.
