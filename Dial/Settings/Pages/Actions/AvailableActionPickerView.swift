import Foundation
import Luminare
import SwiftUI

nonisolated enum AvailableActionPickerModel {
    static func availableActions(catalog: [DialAction], existingIDs: Set<UUID>) -> [DialAction] {
        catalog.filter { $0.kind != .none && !existingIDs.contains($0.id) }
    }

    static func filteredActions(_ actions: [DialAction], query: String) -> [DialAction] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return actions }

        return actions.compactMap { action -> (DialAction, Int)? in
            fuzzyScore(action.name, query).map { (action, $0) }
        }
        .sorted { lhs, rhs in
            lhs.1 == rhs.1 ? lhs.0.name.localizedStandardCompare(rhs.0.name) == .orderedAscending : lhs.1 < rhs.1
        }
        .map(\.0)
    }

    private static func fuzzyScore(_ text: String, _ pattern: String) -> Int? {
        let text = text.lowercased()
        if text.hasPrefix(pattern) { return 0 }
        if text.contains(pattern) { return 1 }

        var textIndex = text.startIndex
        var patternIndex = pattern.startIndex
        while textIndex < text.endIndex, patternIndex < pattern.endIndex {
            if text[textIndex] == pattern[patternIndex] {
                patternIndex = pattern.index(after: patternIndex)
            }
            textIndex = text.index(after: textIndex)
        }
        return patternIndex == pattern.endIndex ? 2 : nil
    }
}

struct AvailableActionPickerView: View {
    let actions: [DialAction]
    let onSelect: (DialAction) -> Void

    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool

    private var filteredActions: [DialAction] {
        AvailableActionPickerModel.filteredActions(actions, query: searchText)
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search actions…", text: $searchText)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .padding(12)

            Divider()

            if filteredActions.isEmpty {
                ContentUnavailableView(
                    searchText.isEmpty ? "All Actions Added" : "No Results",
                    systemImage: "magnifyingglass"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredActions) { action in
                            Button {
                                onSelect(action)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: action.symbolName)
                                        .frame(width: 18)

                                    Text(action.name)
                                        .lineLimit(1)

                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                            }
                            .buttonStyle(.luminare)
                            .luminareRoundingBehavior(top: true, bottom: true)
                            .luminareMinHeight(32)
                        }
                    }
                    .padding(8)
                }
            }
        }
        .frame(width: 300, height: 300)
        .onAppear {
            searchText = ""
            Task { @MainActor in
                isSearchFocused = true
            }
        }
    }
}
