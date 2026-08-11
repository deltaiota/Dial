import Foundation
import Luminare
import SFSafeSymbols
import SwiftUI

nonisolated enum AvailableActionPickerModel {
    static func availableActions(catalog: [DialAction], existingIDs: Set<UUID>) -> [DialAction] {
        catalog.filter { $0.kind != .none && !existingIDs.contains($0.id) }
    }

    static func availableProviders(
        _ providers: [ActionProvider],
        existingIDs: Set<UUID>
    ) -> [ActionProvider] {
        providers.compactMap { provider in
            let actions = availableActions(catalog: provider.actions, existingIDs: existingIDs)
            guard !actions.isEmpty else { return nil }
            return ActionProvider(
                id: provider.id,
                name: provider.name,
                sourceName: provider.sourceName,
                actions: actions,
                isBuiltin: provider.isBuiltin
            )
        }
        .sorted { lhs, rhs in
            if lhs.isBuiltin != rhs.isBuiltin { return lhs.isBuiltin }
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }
    }

    static func filteredProviders(_ providers: [ActionProvider], query: String) -> [ActionProvider] {
        providers.compactMap { provider in
            let actions = filteredActions(provider.actions, query: query)
            guard !actions.isEmpty else { return nil }
            return ActionProvider(
                id: provider.id,
                name: provider.name,
                sourceName: provider.sourceName,
                actions: actions,
                isBuiltin: provider.isBuiltin
            )
        }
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
    let providers: [ActionProvider]
    let onSelect: (DialAction) -> Void

    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool

    private static let translucentButtonSurfaceStyle: LuminareSurfaceStyle = {
        let fillStyle: LuminareFillStyle<AnyShapeStyle, AnyShapeStyle, AnyShapeStyle> = .init(
            normal: AnyShapeStyle(Color.clear),
            hovering: AnyShapeStyle(Color.primary.opacity(0.07)),
            pressed: AnyShapeStyle(Color.primary.opacity(0.12))
        )
        let borderStyle: LuminareBorderStyle<AnyShapeStyle, AnyShapeStyle, AnyShapeStyle> = .init(
            normal: AnyShapeStyle(Color.clear),
            hovering: AnyShapeStyle(Color.primary.opacity(0.1)),
            pressed: AnyShapeStyle(Color.primary.opacity(0.14))
        )
        let buttonStyle = LuminareSurfaceStyle.ButtonStyle(
            fillStyle: fillStyle,
            borderStyle: borderStyle
        )
        return .init(
            lightStyle: .init(),
            darkStyle: .init(),
            buttonLightStyle: buttonStyle,
            buttonDarkStyle: buttonStyle
        )
    }()

    private var filteredProviders: [ActionProvider] {
        AvailableActionPickerModel.filteredProviders(providers, query: searchText)
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search actions…", text: $searchText)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .padding(12)

            Divider()

            if filteredProviders.isEmpty {
                ContentUnavailableView(searchText.isEmpty ? "All Actions Added" : "No Results", systemSymbol: .magnifyingglass)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(filteredProviders) { provider in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(provider.name)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)

                                ForEach(provider.actions) { action in
                                    Button {
                                        onSelect(action)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemSymbol: action.symbol)
                                                .frame(width: 18)

                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(action.name)
                                                    .fontWeight(.regular)
                                                    .lineLimit(1)

                                                if !provider.isBuiltin, let sourceName = provider.sourceName {
                                                    Text(sourceName)
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }

                                            Spacer()
                                        }
                                        .padding(.horizontal, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(.luminare)
                                    .luminareFilledStates([.hovering, .pressed])
                                    .luminareBorderedStates(.hovering)
                                    .luminareMinHeight(provider.isBuiltin ? 32 : 42)
                                }
                            }
                        }
                    }
                    .padding(8)
                    .luminareCornerRadius(12)
                    .luminareSurfaceStyle(Self.translucentButtonSurfaceStyle)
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
