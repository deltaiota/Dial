# Dial

[简体中文](Docs/简体中文.md)

Dial is a macOS menu bar app for Microsoft Surface Dial. Turn the dial to scroll, adjust volume or brightness, control playback or switch apps. A separate adapter adds timeline controls for DaVinci Resolve.

## Run from Source

Use macOS 15 or later and Xcode with Swift 6.2 or later. Open [Dial.xcworkspace](Dial.xcworkspace/) so that both the host and the optional adapter are available. Choose the **Dial** scheme, select **My Mac** and run. The host works without the Resolve adapter.

1. Pair the Surface Dial in **System Settings → Bluetooth**. In the menu bar, choose **Connect to Surface Dial** if it hasn’t connected automatically.
2. Open **Settings → Device**. Press and rotate the dial to check the button state and direction. If neither changes, choose **Reconnect**.
3. In **General → Permissions**, grant Accessibility access for actions that send input to other apps.
4. Open **Actions** to add or reorder actions. Switch to the app you want to control: the available actions depend on the frontmost app.

## Choose an Action

Hold the dial still until the circular menu appears. Turn to highlight an action, then release to select it. Turning **before** the menu opens sends a press-and-turn gesture instead. Change the delay in **General → Gesture Recognition**.

| Action | Turn | Click |
| --- | --- | --- |
| Scroll | Scroll vertically, or hold and turn to scroll horizontally | Middle click |
| Volume | Adjust output volume | Mute or unmute |
| Brightness | Adjust display brightness | Toggle keyboard illumination |
| Media | Seek backward or forward | Play or pause; double-click to skip |
| Applications | Switch apps | Next window in the current app; double-click for the previous one |

If a single click feels delayed, check the double-click interval. Actions with mutually exclusive single and double clicks wait to see whether you click again.

## DaVinci Resolve

Run the **DialResolveAdapter** scheme. Open a timeline in Resolve, allow external scripting and click **Test connection** in the adapter app. The bridge uses `/usr/bin/python3` and Blackmagic’s scripting API. A successful connection shows the current page and timecode.

In Dial, open **Settings → Adapters → Manage Adapters** to enable the extension, then add the Resolve actions under **Actions**. If the extension appears but the playhead won’t move, test the connection again with a timeline open. Enabling the extension doesn’t enable scripting in Resolve.

## Development

In a Debug build, open **About → Open Dial Input Inspector**. Pick a sample or use **Record** and **Stop** with a real Dial. Release the button before stopping. **Save** and **Open** exchange JSON recordings; **Clear** clears the log only. **Replay** shows gestures without running actions. **Run Actions in 3s** gives you time to focus another app, then executes real actions with that app’s settings. Stop or close the inspector to cancel.

For a gesture-only run without a Dial, pass `--dial-replay` and `turn`, `doubleClick`, `pressTurn`, `menu`, or a JSON path to `Dial.app/Contents/MacOS/Dial` (Debug). It prints gestures as JSON and exits. Each `frames` entry in a version 1 recording has an `offsetUS` from the first report and `bytes` including the HID report ID. For example, a 45° counterclockwise turn:

```json
{"version":1,"frames":[{"offsetUS":0,"bytes":[1,0,211,255]}]}
```

### Virtual Dial

Run `cd Tools/DialSimulator && xcodegen generate`, then build the **DialSimulator** scheme for macOS. Invoke `DialSimulator.app/Contents/MacOS/DialSimulator` from Terminal. `inspect pressTurn` prints timed packets; `descriptor` writes the binary HID descriptor to stdout. For offline use, build with `CODE_SIGNING_ALLOWED=NO`.

`verify pressTurn` (quit Dial first) and `send pressTurn` (start Dial first) require a development profile granting [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) to the **simulator**, not Dial. Select the matching team and app ID in Xcode. Disconnect physical Dials. `verify` checks discovery, input, haptic reports and removal with the production HID manager. `send` can trigger real actions; open Input Inspector first for observation only. Replace `pressTurn` with any sample or recording path. The descriptor models Dial’s reports, not Bluetooth or motor behavior.

### Tests

Use **Product → Test** with the Dial scheme for host tests. The adapter protocol and Resolve timecode logic also have their own Swift package tests:

```sh
swift test --package-path Packages/DialAdapterKit
swift test --package-path Adapters/Resolve/Packages/ResolveAdapterCore
```

See [Design decisions](DECISIONS.md) for device ownership, gesture handling and the adapter protocol.
