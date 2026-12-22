import Defaults
import Foundation
import Observation

nonisolated struct ActionProfile: Codable, Defaults.Serializable, Equatable {
    var actions: [DialAction]
    var activeIDs: [UUID]
    var mediaDestination: MediaDestination

    mutating func synchronizeOrder() {
        let enabled = Set(activeIDs)
        activeIDs = actions.compactMap { enabled.contains($0.id) ? $0.id : nil }
    }

    @discardableResult
    mutating func insert(_ action: DialAction, enabled: Bool = true, at index: Int = 0) -> Bool {
        guard !actions.contains(where: { $0.id == action.id }) else { return false }
        let index = min(max(index, actions.startIndex), actions.endIndex)
        actions.insert(action, at: index)
        if enabled { activeIDs.insert(action.id, at: min(index, activeIDs.endIndex)) }
        return true
    }

    mutating func remove(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        actions.removeAll { ids.contains($0.id) }
        activeIDs.removeAll { ids.contains($0) }
        for index in actions.indices {
            if let secondary = actions[index].secondaryActionID, ids.contains(secondary) {
                actions[index].secondaryActionID = nil
            }
        }
    }

    @MainActor func availableActions(for identifier: String?, previewAll: Bool = false) -> [DialAction] {
        var result: [DialAction] = []
        result.reserveCapacity(min(activeIDs.count, DialRingLayout.capacity))
        for id in activeIDs {
            guard let action = actions.first(where: { $0.id == id }),
                  previewAll || action.isCompatible(with: identifier), action.isInstalled else { continue }
            result.append(action)
            if result.count == DialRingLayout.capacity { break }
        }
        return result
    }
}

@MainActor
@Observable
final class ActionProfiles {
    private(set) var global: ActionProfile
    private(set) var applications: [String: ActionProfile]

    init() {
        let global = ActionProfile(
            actions: Defaults[.systemActions], activeIDs: Defaults[.activeActionIDs], mediaDestination: Defaults[.mediaDestination]
        )
        self.global = global
        var profiles = Defaults[.applicationProfiles]
        let assignments = Defaults[.applicationActionIDs]
        if !assignments.isEmpty {
            for (identifier, ids) in assignments where profiles[identifier] == nil {
                let actions = ids.compactMap { id in global.actions.first { $0.id == id } }
                profiles[identifier] = ActionProfile(actions: actions, activeIDs: actions.map(\.id), mediaDestination: global.mediaDestination)
            }
            Defaults[.applicationProfiles] = profiles
            Defaults.reset(.applicationActionIDs)
        }
        self.applications = profiles
    }

    func profileID(for identifier: String?) -> String? {
        guard let identifier, applications[identifier] != nil else { return nil }
        return identifier
    }

    func profile(for identifier: String?) -> ActionProfile {
        identifier.flatMap { applications[$0] } ?? global
    }

    func save(_ profile: ActionProfile, for identifier: String?) {
        if let identifier {
            guard applications[identifier] != profile else { return }
            applications[identifier] = profile
            Defaults[.applicationProfiles] = applications
        } else {
            if global.actions != profile.actions { Defaults[.systemActions] = profile.actions }
            if global.activeIDs != profile.activeIDs { Defaults[.activeActionIDs] = profile.activeIDs }
            if global.mediaDestination != profile.mediaDestination { Defaults[.mediaDestination] = profile.mediaDestination }
            global = profile
        }
    }

    func refreshActions(using refresh: ([DialAction]) -> [DialAction]) {
        let refreshed = refresh(global.actions)
        if global.actions != refreshed {
            global.actions = refreshed
            Defaults[.systemActions] = refreshed
        }
        var changed = false
        for (id, profile) in applications {
            let actions = refresh(profile.actions)
            if actions != profile.actions {
                applications[id]?.actions = actions
                changed = true
            }
        }
        if changed { Defaults[.applicationProfiles] = applications }
    }

    func remove(_ identifier: String) {
        applications[identifier] = nil
        Defaults[.applicationProfiles] = applications
        Defaults[.applicationSelections][identifier] = nil
    }

    func storedSelection(for identifier: String?) -> UUID? {
        guard let identifier else { return Defaults[.currentActionID] }
        return Defaults[.applicationSelections][identifier]
    }

    func selectedID(for identifier: String?) -> UUID? {
        if let saved = storedSelection(for: identifier) { return saved }
        return profileID(for: identifier) == nil ? Defaults[.currentActionID] : nil
    }

    func remember(_ id: UUID?, for identifier: String?) {
        if let identifier {
            var selections = Defaults[.applicationSelections]
            guard selections[identifier] != id else { return }
            selections[identifier] = id
            Defaults[.applicationSelections] = selections
        } else {
            Defaults[.currentActionID] = id
        }
    }
}
