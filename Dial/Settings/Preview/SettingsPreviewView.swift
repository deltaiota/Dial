import AppKit
import Defaults
import Luminare
import SFSafeSymbols
import SwiftUI

@MainActor
enum SettingsPreviewAppearance {
    static func colorOverride(appearsActive: Bool) -> Color? {
        appearsActive ? nil : Color(nsColor: .disabledControlTextColor)
    }
}

nonisolated enum SettingsPreviewModel {
    static func actions(
        catalog: [DialAction],
        activeIDs: [UUID],
        selectedID: UUID? = nil,
        mockedApplicationBundleIdentifier: String? = nil
    ) -> [DialAction] {
        var actions = activeIDs.compactMap { id in
            catalog.first(where: { $0.id == id })
        }
        if let selectedID,
           !actions.contains(where: { $0.id == selectedID }),
           let selectedAction = catalog.first(where: { $0.id == selectedID }) {
            actions.append(selectedAction)
        }
        if selectedID == nil, let mockedApplicationBundleIdentifier {
            actions.removeAll { !$0.isCompatible(with: mockedApplicationBundleIdentifier) }
        }
        if actions.count > DialRingLayout.capacity { actions.removeLast(actions.count - DialRingLayout.capacity) }
        return actions
    }
}

struct SettingsPreviewView: View {
    let selectedActionID: UUID?
    @Binding var mockedApplicationBundleIdentifier: String?
    let showsMockApplicationPicker: Bool

    init(
        selectedActionID: UUID?,
        mockedApplicationBundleIdentifier: Binding<String?> = .constant(nil),
        showsMockApplicationPicker: Bool = false
    ) {
        self.selectedActionID = selectedActionID
        self._mockedApplicationBundleIdentifier = mockedApplicationBundleIdentifier
        self.showsMockApplicationPicker = showsMockApplicationPicker
    }

    @Default(.systemActions) private var actions
    @Default(.activeActionIDs) private var activeActionIDs
    @Default(.dialMenuRotationMode) private var rotationMode

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    @State private var previewState = DialMenuPreviewState(actionCount: 1)
    @State private var animatesPanRotation = true
    @State private var isPreviewPresented = false

    private let theme = ThemeColorController.shared

    private struct PreviewTaskID: Hashable {
        let rotationMode: DialMenuRotationMode
        let actionIDs: [UUID]
        let reduceMotion: Bool
        let selectedActionID: UUID?
        let mockedApplicationBundleIdentifier: String?
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.black.opacity(0.03), Color.cyan.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if previewActions.isEmpty {
                let filtered = mockedApplicationBundleIdentifier != nil && !activeActionIDs.isEmpty
                Label {
                    if filtered {
                        Text("No Compatible Actions")
                    } else {
                        Text("No Actions Enabled")
                    }
                } icon: {
                    Image(systemSymbol: .switch2)
                }
                .font(.body.weight(.medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.thickMaterial, in: .capsule)
            } else {
                DialMenuContentView(
                    actions: previewActions,
                    selectedIndex: previewState.selectedIndex,
                    selectionPosition: previewState.selectionPosition,
                    rotationMode: previewState.rotationMode,
                    previewFanAngle: previewState.fanAngle,
                    previewPanAngle: previewState.panAngle,
                    animatesPanRotation: animatesPanRotation,
                    isPresented: isPreviewPresented,
                    colorOverride: SettingsPreviewAppearance.colorOverride(
                        appearsActive: appearsActive
                    )
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Dial menu preview")
                .accessibilityValue(previewAccessibilityValue)
                .accessibilityHidden(!isPreviewPresented)
                .animation(.smooth(duration: 0.2), value: appearsActive)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if showsMockApplicationPicker {
                MockApplicationPicker(actions: actions, selection: $mockedApplicationBundleIdentifier)
                    .padding(.bottom, 20)
                    .transition(.opacity)
            }
        }
        .task(id: previewTaskID) {
            await runPreviewSequence()
        }
    }

    private var previewActions: [DialAction] {
        SettingsPreviewModel.actions(
            catalog: actions,
            activeIDs: activeActionIDs,
            selectedID: selectedActionID,
            mockedApplicationBundleIdentifier: mockedApplicationBundleIdentifier
        )
    }

    private var selectedPreviewIndex: Int? {
        selectedActionID.flatMap { id in
            previewActions.firstIndex(where: { $0.id == id })
        }
    }

    private var previewTaskID: PreviewTaskID {
        PreviewTaskID(
            rotationMode: rotationMode,
            actionIDs: previewActions.map(\.id),
            reduceMotion: reduceMotion,
            selectedActionID: selectedActionID,
            mockedApplicationBundleIdentifier: mockedApplicationBundleIdentifier
        )
    }

    private var previewAccessibilityValue: String {
        guard previewActions.indices.contains(previewState.selectedIndex) else { return "" }
        return previewActions[previewState.selectedIndex].name
    }

    private func runPreviewSequence() async {
        guard !previewActions.isEmpty else {
            isPreviewPresented = false
            return
        }
        if let selectedPreviewIndex {
            animatesPanRotation = true
            isPreviewPresented = true
            updatePreview {
                previewState.transition(to: rotationMode, actionCount: previewActions.count)
                previewState.select(index: selectedPreviewIndex, actionCount: previewActions.count)
            }
            return
        }

        animatesPanRotation = false
        isPreviewPresented = false
        updatePreview {
            previewState.switchMode(to: rotationMode, actionCount: previewActions.count)
        }
        await Task.yield()
        animatesPanRotation = true

        if reduceMotion {
            isPreviewPresented = true
            return
        }
        do {
            while !Task.isCancelled {
                try await waitUntilActive()
                isPreviewPresented = true
                try await Task.sleep(for: .seconds(0.8))

                let actionCount = previewActions.count
                for _ in 0 ..< actionCount {
                    try await waitUntilActive()
                    updatePreview {
                        previewState.advance(actionCount: actionCount)
                    }
                    try await Task.sleep(for: .seconds(1.0))
                }

                try await Task.sleep(for: .seconds(0.25))
                isPreviewPresented = false
                try await Task.sleep(for: .seconds(0.8))
            }
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    private func waitUntilActive() async throws {
        while !NSApp.isActive {
            try await Task.sleep(for: .seconds(0.5))
        }
    }

    private func updatePreview(_ update: () -> Void) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28), update)
    }
}
