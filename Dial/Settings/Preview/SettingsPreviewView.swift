import AppKit
import Defaults
import SwiftUI

struct SettingsPreviewView: View {
    @Default(.systemActions) private var actions
    @Default(.activeActionIDs) private var activeActionIDs
    @Default(.dialMenuRotationMode) private var rotationMode

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var previewState = DialMenuPreviewState(actionCount: 1)
    @State private var animatesPanRotation = true

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.black.opacity(0.03), Color.cyan.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            DialMenuContentView(
                actions: previewActions,
                selectedIndex: previewState.selectedIndex,
                selectionPosition: previewState.selectionPosition,
                rotationMode: previewState.rotationMode,
                previewFanAngle: previewState.fanAngle,
                previewPanAngle: previewState.panAngle,
                animatesPanRotation: animatesPanRotation
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: rotationMode) {
            await runPreviewSequence()
        }
        .onChange(of: previewActions.map(\.id)) {
            updatePreview {
                previewState.normalizeSelection(actionCount: previewActions.count)
                previewState.transition(to: rotationMode, actionCount: previewActions.count)
            }
        }
    }

    private var previewActions: [DialAction] {
        let configured = activeActionIDs.compactMap { id in
            actions.first(where: { $0.id == id })
        }
        return configured.isEmpty ? actions : configured
    }

    private func runPreviewSequence() async {
        animatesPanRotation = false
        updatePreview {
            previewState.switchMode(to: rotationMode, actionCount: previewActions.count)
        }
        await Task.yield()
        animatesPanRotation = true

        do {
            try await Task.sleep(for: .seconds(1.2))
            while !Task.isCancelled {
                guard NSApp.isActive else {
                    try await Task.sleep(for: .seconds(0.5))
                    continue
                }
                updatePreview {
                    previewState.advance(actionCount: previewActions.count)
                }
                try await Task.sleep(for: .seconds(1.2))
            }
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    private func updatePreview(_ update: () -> Void) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28), update)
    }
}
