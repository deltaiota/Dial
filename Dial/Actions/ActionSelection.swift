import Foundation

nonisolated struct ActionSelection {
    private(set) var actions: [DialAction] = []
    private(set) var position = 0
    private var originalPosition: Int?
    var menuIsPresented: Bool { originalPosition != nil }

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

    mutating func beginMenu() { originalPosition = position }

    #if DEBUG
        mutating func appendCommands(_ commands: [DialAction]) {
            let slot = index
            actions += commands
            select(index: slot)
        }

        mutating func removeCommands(_ count: Int) {
            let slot = index
            actions.removeLast(count)
            if slot < actions.count { select(index: slot) }
        }
    #endif

    mutating func move(_ steps: Int) { position += steps }

    mutating func finishMenu(commit: Bool) {
        if !commit, let originalPosition { position = originalPosition }
        originalPosition = nil
    }
}
