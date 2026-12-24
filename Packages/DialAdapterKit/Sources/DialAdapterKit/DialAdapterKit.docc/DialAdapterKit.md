# ``DialAdapterKit``

Build isolated ExtensionKit adapters that add actions to Dial.

## Overview

An adapter is an app that embeds a non-UI ExtensionKit extension. Dial discovers enabled extensions at the fixed ``DialAdapterExtensionPoint/identifier``, connects over XPC, and asks the extension for ``DialAdapterMetadata``. The metadata describes where the actions apply, how they appear, which inputs they support, and which settings Dial should show.

Implement ``DialAdapterHandler`` as an actor and expose it with ``DialAdapterService``. During an interaction, Dial opens a ``DialAdapterSession``, sends ``DialAdapterEvent`` values, and presents the typed feedback in ``DialAdapterOutput``. The container app is for installation, setup, and help; interaction logic belongs in the extension or a shared package.

Start from the copyable `Templates/Adapter` project. It contains a working stepped counter, localized metadata, settings, an embedded extension, and handler tests.

> Important: DialAdapterKit supports macOS 15 and later. The adapter template uses Swift 6 and ExtensionKit APIs from the current macOS SDK, with availability handling for modern extension-point binding.

## Topics

### Essentials

- <doc:CreatingAnAdapter>
- <doc:EventsAndFeedback>
- <doc:TestingAndDiagnostics>

### Extension Service

- ``DialAdapterHandler``
- ``DialAdapterService``
- ``DialAdapterXPCProtocol``
- ``DialAdapterExtensionPoint``

### Metadata and Settings

- ``DialAdapterMetadata``
- ``DialAdapterAction``
- ``DialActionInputDescription``
- ``DialActionInput``
- ``DialClickPolicy``
- ``DialAdapterRotationMode``
- ``DialAdapterCommandDismissal``
- ``DialAdapterApplicationCompatibility``
- ``DialAdapterConfigurationField``
- ``DialAdapterConfigurationValue``

### Requests and Responses

- ``DialAdapterRequest``
- ``DialAdapterSession``
- ``DialAdapterEvent``
- ``DialAdapterResponse``
- ``DialAdapterOutput``
- ``DialAdapterFeedback``
- ``DialAdapterChoice``
- ``DialAdapterHostAction``
- ``DialAdapterFailure``

### Color Feedback

- ``HUDColor``
- ``HUDColorSelection``
