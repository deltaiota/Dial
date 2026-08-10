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
                ContentUnavailableView("No Actions Enabled", systemSymbol: .switch2, description: Text("Enable an action in Actions to preview the Dial menu."))
                    .frame(maxWidth: 300)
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

            if showsMockApplicationPicker {
                VStack {
                    Spacer()
                    LuminareCompose {
                        Picker("", selection: mockApplicationSelection) {
                            MockApplicationLabel(application: .allApplications)
                                .tag(MockApplication.allApplications)

                            if mockApplications.count > 1 {
                                Divider()
                                ForEach(mockApplications.dropFirst()) { application in
                                    MockApplicationLabel(application: application)
                                        .tag(application)
                                }
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 170)
                    } label: {
                        Text("Preview application")
                            .fixedSize()
                    }
                    .frame(width: 310)
                    .padding(.bottom, 16)
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var mockApplications: [MockApplication] {
        MockApplicationCatalog.applications(actions: actions)
    }

    private var mockApplicationSelection: Binding<MockApplication> {
        Binding(
            get: {
                mockApplications.first { application in
                    application.bundleIdentifier == mockedApplicationBundleIdentifier
                } ?? .allApplications
            },
            set: { mockedApplicationBundleIdentifier = $0.bundleIdentifier }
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
