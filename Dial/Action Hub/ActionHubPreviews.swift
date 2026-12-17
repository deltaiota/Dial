import SwiftUI

#if DEBUG
    #Preview("Action Hub Gallery") {
        VStack(alignment: .leading, spacing: 22) {
            Text("Playback")
                .font(.headline)
            HStack(alignment: .bottom, spacing: 18) {
                ActionHubPreviewItem(title: "96 pt", size: 96, hud: .playback(.init(
                    itemID: "Long form",
                    position: 3723,
                    duration: 7384,
                    isPlaying: true
                )))
                ActionHubPreviewItem(title: "112 pt", size: 112, hud: .playback(.init(
                    itemID: "Paused",
                    position: 245,
                    duration: 3600,
                    isPlaying: false
                )))
                ActionHubPreviewItem(title: "144 pt", size: 144, hud: .playback(.init(
                    itemID: "Near end",
                    position: 7150,
                    duration: 7384,
                    isPlaying: true
                )))
            }

            Divider()

            Text("Media notices")
                .font(.headline)
            HStack(spacing: 14) {
                ForEach(ActionHubPreviewData.mediaNotices.indices, id: \.self) { index in
                    ActionHubHUDPreview(size: 96, hud: .mediaNotice(ActionHubPreviewData.mediaNotices[index]))
                }
            }
        }
        .padding(24)
    }

    private struct ActionHubPreviewItem: View {
        let title: LocalizedStringKey
        let size: CGFloat
        let hud: ActionHUD

        var body: some View {
            VStack(spacing: 8) {
                ActionHubHUDPreview(size: size, hud: hud)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private struct ActionHubHUDPreview: View {
        let size: CGFloat
        let hud: ActionHUD

        var body: some View {
            ActionHubStage(size: size) {
                ActionTrack(hud: hud, size: size, accent: AnyShapeStyle(Color.accentColor))
            } content: {
                ActionHUDReadout(hud: hud, size: size)
            }
        }
    }

    private enum ActionHubPreviewData {
        static let mediaNotices: [MediaNotice] = [
            .needsAccess,
            .noPlayer,
            .multiplePlayers,
            .unsupported,
            .unavailable
        ]
    }
#endif
