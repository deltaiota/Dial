import CryptoKit
import Defaults
import DialAdapterKit
import Foundation
import Observation

@MainActor
@Observable
final class ActionRouter {
    static let shared = ActionRouter()

    private(set) var actions: [DialAction] = []
    private(set) var selectedIndex = 0
    private(set) var selectionPosition = 0
    private(set) var menuIsPresented = false
    private(set) var activeApplicationBundleIdentifier: String?
    private(set) var adapterDisplayValue: String?
    private(set) var adapterDisplaySubtitle: String?

    var currentAction: DialAction? {
        actions.indices.contains(selectedIndex) ? actions[selectedIndex] : nil
    }

    private let systemExecutor: SystemActionExecutor
    private let adapterExecutor: AdapterActionExecutor
    private let device: SurfaceDialDevice

    init(
        systemExecutor: SystemActionExecutor = .init(),
        device: SurfaceDialDevice = .shared
    ) {
        self.systemExecutor = systemExecutor
        self.device = device
        self.adapterExecutor = AdapterActionExecutor(
            systemExecutor: systemExecutor,
            device: device
        )
        adapterExecutor.outputHandler = { [weak self] output in
            self?.adapterDisplayValue = output?.displayValue
            self?.adapterDisplaySubtitle = output?.displaySubtitle
        }
        reloadActions()
    }

    func applicationDidChange(to bundleIdentifier: String?) {
        adapterExecutor.endSession()
        activeApplicationBundleIdentifier = bundleIdentifier
        reloadActions()
    }

    func handle(_ gesture: DialGesture) {
        switch gesture {
        case .menuBegan:
            device.configureRotationFeedback(.none)
            menuIsPresented = true
        case let .menuChanged(delta):
            selectRelative(delta)
        case .menuCommitted:
            menuIsPresented = false
            synchronizeRotationFeedback()
        case .cancelled:
            menuIsPresented = false
            synchronizeRotationFeedback()
            systemExecutor.cancelAll()
            adapterExecutor.cancel()
        default:
            guard let currentAction else { return }
            let feedback = effectiveRotationFeedback(for: currentAction)
            device.configureRotationFeedback(feedback)
            if feedback == .continuous, gesture.hasRotation {
                device.playContinuousFeedback()
            }
            switch currentAction.kind {
            case let .adapter(configuration):
                adapterExecutor.perform(gesture, configuration: configuration)
            default:
                systemExecutor.perform(gesture, for: currentAction)
            }
        }
    }

    func selectAction(id: UUID) {
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
        adapterExecutor.endSession()
        let count = actions.count
        let direct = index - selectedIndex
        let forward = direct >= 0 ? direct : direct + count
        let backward = direct <= 0 ? direct : direct - count
        selectionPosition += abs(forward) <= abs(backward) ? forward : backward
        selectedIndex = index
        Defaults[.currentActionID] = id
        synchronizeRotationFeedback()
    }

    func reloadActions() {
        let catalog = Defaults[.systemActions]
        let configuredIDs = activeApplicationBundleIdentifier
            .flatMap { Defaults[.applicationActionIDs][$0] }
            ?? Defaults[.activeActionIDs]
        let configuredSystemActions = configuredIDs.compactMap { id in
            catalog.first(where: { $0.id == id })
        }
        let systemActions = configuredSystemActions.isEmpty ? catalog : configuredSystemActions

        let adapterActions: [DialAction] = if let bundleIdentifier = activeApplicationBundleIdentifier,
                                              let adapter = AdapterRegistry.shared.adapterSupporting(bundleIdentifier: bundleIdentifier) {
            actions(from: adapter)
        } else {
            []
        }
        actions = adapterActions + systemActions

        if let currentID = Defaults[.currentActionID],
           let index = actions.firstIndex(where: { $0.id == currentID }) {
            selectedIndex = index
        } else {
            selectedIndex = 0
            Defaults[.currentActionID] = actions.first?.id
        }
        selectionPosition = selectedIndex
        synchronizeRotationFeedback()
    }

    private func selectRelative(_ delta: Int) {
        guard !actions.isEmpty, delta != 0 else { return }
        adapterExecutor.endSession()
        let steps = delta
        selectionPosition += steps
        selectedIndex = (selectedIndex + steps % actions.count + actions.count) % actions.count
        Defaults[.currentActionID] = actions[selectedIndex].id
        if Defaults[.globalHapticsEnabled] {
            device.playSteppedHaptic()
        }
    }

    private func effectiveRotationFeedback(for action: DialAction) -> DialRotationFeedback {
        Defaults[.globalHapticsEnabled] ? action.rotationFeedback : .none
    }

    private func synchronizeRotationFeedback() {
        if menuIsPresented {
            device.configureRotationFeedback(.none)
            return
        }
        guard let currentAction else {
            device.configureRotationFeedback(.none)
            return
        }
        device.configureRotationFeedback(effectiveRotationFeedback(for: currentAction))
    }

    private func actions(from client: AdapterClient) -> [DialAction] {
        guard let metadata = client.metadata else { return [] }
        let configuration = Dictionary(uniqueKeysWithValues: metadata.configuration.map { field in
            (field.id, field.defaultValue)
        })

        return metadata.actions.map { action in
            let seed = "\(client.id):\(metadata.identifier):\(action.id)"
            return DialAction(
                id: Self.stableUUID(seed),
                name: action.name,
                symbolName: action.symbolName,
                kind: .adapter(
                    .init(
                        extensionBundleIdentifier: client.id,
                        adapterIdentifier: metadata.identifier,
                        actionID: action.id,
                        configuration: configuration
                    )
                ),
                hapticsEnabled: false
            )
        }
    }

    private static func stableUUID(_ seed: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(seed.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}

private extension DialGesture {
    var hasRotation: Bool {
        switch self {
        case .rotate, .pressAndRotate:
            true
        default:
            false
        }
    }
}

private extension DialAdapterConfigurationField {
    var defaultValue: DialAdapterConfigurationValue {
        switch kind {
        case let .toggle(defaultValue): .bool(defaultValue)
        case let .number(defaultValue, _, _): .number(defaultValue)
        case let .choice(defaultValue, _): .string(defaultValue)
        case let .text(defaultValue): .string(defaultValue)
        }
    }
}
