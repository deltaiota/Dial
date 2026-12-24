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
        position = actions.firstIndex { !$0.isCommand && $0.id == selectedID } ?? actions.firstIndex { !$0.isCommand } ?? 0
    }

    mutating func select(index: Int) {
        position = DialRingLayout.nearestPosition(index: index, count: actions.count, relativeTo: position)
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

    @discardableResult
    mutating func finishMenu(commit: Bool) -> UUID? {
        guard let origin = originalPosition else { return nil }
        originalPosition = nil
        if !commit { position = origin }
        let action = actions[Self.index(origin, count: actions.count)]
        return action.isCommand ? nil : action.id
    }
}
