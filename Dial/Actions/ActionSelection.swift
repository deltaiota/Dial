import Foundation

/// Menu highlights use the visible ring's coordinates; the saved position always belongs to the full list.
nonisolated struct ActionSelection {
    enum Scope { case all, quick, emptyQuick }

    private(set) var actions: [DialAction] = []
    private(set) var position = 0
    private(set) var scope: Scope?
    private var originalPosition = 0
    private var allActions: [DialAction] = []

    var index: Int { Self.index(position, count: actions.count) }
    var current: DialAction? { actions.isEmpty ? nil : actions[index] }

    private static func index(_ position: Int, count: Int) -> Int {
        count == 0 ? 0 : (position % count + count) % count
    }

    mutating func load(_ actions: [DialAction], selectedID: UUID? = nil) {
        self = Self()
        self.actions = actions
        position = actions.firstIndex { $0.id == selectedID } ?? 0
    }

    mutating func select(index: Int) {
        position = DialRingLayout.nearestPosition(index: index, count: actions.count, relativeTo: position)
    }

    mutating func restore(id: UUID, position: Int) {
        guard let target = actions.firstIndex(where: { $0.id == id }) else { return }
        self.position = DialRingLayout.nearestPosition(index: target, count: actions.count, relativeTo: position)
    }

    mutating func advance() {
        guard !actions.isEmpty else { return }
        let start = index
        let distance = (1 ... actions.count).first { actions[(start + $0) % actions.count].isQuickAction } ?? 1
        if distance < actions.count { position += distance }
    }

    mutating func beginMenu() {
        originalPosition = position
        allActions = actions
        scope = .all
    }

    mutating func move(_ steps: Int) {
        position += steps
        if scope == .emptyQuick { scope = .all }
    }

    mutating func toggleScope() {
        if scope == .quick {
            showAll(selecting: current?.id)
        } else {
            showQuick(selecting: current?.id)
        }
    }

    mutating func toggleFavorite() {
        guard let id = current?.id, let slot = allActions.firstIndex(where: { $0.id == id }) else { return }
        allActions[slot].isQuickAction.toggle()
        if scope == .quick {
            let next = actions[(index + 1) % actions.count].id
            showQuick(selecting: next)
        } else {
            actions = allActions
            scope = .all
        }
    }

    func isFavorite(_ id: UUID) -> Bool {
        allActions.contains { $0.id == id && $0.isQuickAction }
    }

    private mutating func showQuick(selecting id: UUID?) {
        let quick = allActions.filter(\.isQuickAction)
        guard !quick.isEmpty else {
            showAll(selecting: id)
            scope = .emptyQuick
            return
        }
        scope = .quick
        actions = quick
        position = quick.firstIndex { $0.id == id } ?? 0
    }

    private mutating func showAll(selecting id: UUID?) {
        actions = allActions
        scope = .all
        select(index: actions.firstIndex { $0.id == id } ?? 0)
    }

    mutating func finishMenu(commit: Bool) {
        if scope == .quick { showAll(selecting: current?.id) }
        if !commit { position = originalPosition }
        scope = nil
        allActions = []
    }
}
