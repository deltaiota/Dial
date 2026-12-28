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
    let onCreateShortcut: () -> Void
    let onCreateCommand: () -> Void
    let onSelect: (DialAction) -> Void

    @Environment(\.luminareDismiss) private var dismiss
    @State private var searchText = ""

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

    var body: some View {
        let searching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let filteredProviders = searching ? AvailableActionPickerModel.filteredProviders(providers, query: searchText) : providers
        VStack(spacing: 0) {
            LuminareSearchField("Search actions…", text: $searchText)
                .luminareRoundingBehavior(top: true, bottom: false)

            Divider()

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !searching {
                        LuminareControlGroup(.vertical, spacing: 8) {
                            customActionButton(
                                "Create Shortcut…",
                                symbol: .keyboard,
                                identifier: "actions-create-shortcut",
                                action: createShortcut
                            )
                            customActionButton(
                                "Create Command…",
                                symbol: .boltFill,
                                identifier: "actions-create-command",
                                action: createCommand
                            )
                        }

                        if !filteredProviders.isEmpty { Divider() }
                    }

                    if searching, filteredProviders.isEmpty {
                        ContentUnavailableView("No Results", systemSymbol: .magnifyingglass)
                            .frame(maxWidth: .infinity, minHeight: 180)
                    } else {
                        ForEach(filteredProviders) { provider in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(provider.name)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)

                                ForEach(provider.actions) { action in
                                    Button {
                                        select(action)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemSymbol: action.symbol)
                                                .frame(width: 18)

                                            Text(action.name)
                                                .fontWeight(.regular)
                                                .lineLimit(1)

                                            Spacer()
                                        }
                                        .padding(.horizontal, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(.luminare)
                                    .luminareFilledStates([.hovering, .pressed])
                                    .luminareBorderedStates(.hovering)
                                    .luminareMinHeight(32)
                                }
                            }
                        }
                    }
                }
                .padding(8)
                .luminareCornerRadius(12)
                .luminareSurfaceStyle(Self.translucentButtonSurfaceStyle)
            }
        }
        .frame(width: 300, height: !searching && providers.isEmpty ? 128 : 300)
        .onAppear { searchText = "" }
    }

    private func customActionButton(
        _ title: LocalizedStringKey,
        symbol: SFSymbol,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemSymbol: symbol)
                    .frame(width: 18)
                Text(title)
                Spacer()
                Image(systemSymbol: .plus)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.luminare)
        .luminareFilledStates([.hovering, .pressed])
        .luminareBorderedStates(.hovering)
        .luminareMinHeight(32)
        .accessibilityIdentifier(identifier)
    }

    private func createShortcut() {
        dismiss()
        onCreateShortcut()
    }

    private func createCommand() {
        dismiss()
        onCreateCommand()
    }

    private func select(_ action: DialAction) {
        dismiss()
        onSelect(action)
    }
}
