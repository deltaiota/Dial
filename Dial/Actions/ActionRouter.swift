import Defaults
import Foundation
import Observation

@MainActor
@Observable
final class ActionRouter {
    static let shared = ActionRouter()

    private(set) var actions: [DialAction] = []
    private(set) var selectedIndex = 0
    private(set) var menuIsPresented = false
    private(set) var activeApplicationBundleIdentifier: String?

    var currentAction: DialAction? {
        actions.indices.contains(selectedIndex) ? actions[selectedIndex] : nil
    }

    private let executor: SystemActionExecutor
    private let device: SurfaceDialDevice

    init(
        executor: SystemActionExecutor = .init(),
        device: SurfaceDialDevice = .shared
    ) {
        self.executor = executor
        self.device = device
        reloadActions()
    }

    func applicationDidChange(to bundleIdentifier: String?) {
        activeApplicationBundleIdentifier = bundleIdentifier
        reloadActions()
    }

    func handle(_ gesture: DialGesture) {
        switch gesture {
        case .menuBegan:
            menuIsPresented = true
        case let .menuChanged(delta):
            selectRelative(delta)
        case .menuCommitted:
            menuIsPresented = false
        case .cancelled:
            menuIsPresented = false
            executor.cancelAll()
        case .interactionEnded:
            break
        default:
            guard let currentAction else { return }
            executor.perform(gesture, for: currentAction)
            if currentAction.hapticsEnabled, Defaults[.globalHapticsEnabled], gesture.hasRotation {
                device.buzz()
            }
        }
    }

    func selectAction(id: UUID) {
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
        selectedIndex = index
        Defaults[.currentActionID] = id
    }

    func reloadActions() {
        let catalog = Defaults[.systemActions]
        let configuredIDs = activeApplicationBundleIdentifier
            .flatMap { Defaults[.applicationActionIDs][$0] }
            ?? Defaults[.activeActionIDs]
        let resolved = configuredIDs.compactMap { id in catalog.first(where: { $0.id == id }) }
        actions = resolved.isEmpty ? catalog : resolved

        if let currentID = Defaults[.currentActionID],
           let index = actions.firstIndex(where: { $0.id == currentID }) {
            selectedIndex = index
        } else {
            selectedIndex = 0
            Defaults[.currentActionID] = actions.first?.id
        }
    }

    private func selectRelative(_ delta: Int) {
        guard !actions.isEmpty, delta != 0 else { return }
        selectedIndex = (selectedIndex + delta.signum() + actions.count) % actions.count
        Defaults[.currentActionID] = actions[selectedIndex].id
        if Defaults[.globalHapticsEnabled] {
            device.buzz()
        }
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
