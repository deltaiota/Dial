import AppKit
import Defaults
import Luminare
import SwiftUI

struct MediaPlayerSettings: View {
    @Default(.mediaDestination) private var destination
    @State private var running = MediaTarget.running()
    @State private var access: MediaAccess?
    @State private var requesting = false
    @State private var transport = AppleEventTransport()
    @Environment(\.openURL) private var openURL

    private var target: MediaTarget? {
        guard destination != .systemKeys else { return nil }
        return try? MediaTarget.resolve(running, preferred: destination.player)
    }

    var body: some View {
        LuminareSection(footerSpacing: 8) {
            LuminareCompose("Player") {
                Picker("Player", selection: $destination) {
                    Text("Automatic").tag(MediaDestination.automatic)
                    Text("Music").tag(MediaDestination.music)
                    Text("QuickTime Player").tag(MediaDestination.quickTime)
                    Divider()
                    Text("Media keys").tag(MediaDestination.systemKeys)
                }
                .labelsHidden()
                .fixedSize()
            }
            .luminareRoundingBehavior(top: true, bottom: target == nil)

            if let target {
                LuminareButton {
                    switch target.player {
                    case .music: Text("Music access")
                    case .quickTime: Text("QuickTime Player access")
                    }
                } content: {
                    switch access {
                    case .granted: Text("Granted")
                    case .denied: Text("Open Settings…")
                    case .needsRequest: Text("Request…")
                    case .unavailable: Text("Retry")
                    case nil: ProgressView().controlSize(.small)
                    }
                } action: {
                    if access == .denied {
                        openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    } else {
                        requesting = true
                        Task {
                            let result = await transport.access(target, prompt: access == .needsRequest)
                            if target == self.target { access = result }
                            requesting = false
                        }
                    }
                }
                .disabled(requesting || access == nil || access == .granted)
                .luminareRoundingBehavior(bottom: true)
            }
        } footer: {
            Group {
                if destination == .systemKeys {
                    Text("Media keys control playback and tracks, but can’t seek.")
                } else if target == nil {
                    switch destination {
                    case .automatic where running.count > 1: Text("Choose a player when both apps are open.")
                    case .music: Text("Open Music to enable playback control.")
                    case .quickTime: Text("Open QuickTime Player to enable playback control.")
                    default: Text("Open Music or QuickTime Player to enable playback control.")
                    }
                } else if access == .needsRequest || access == .denied {
                    Text("Allow Dial to control playback and seek without switching apps.")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .task(id: target) { await refresh() }
        .onChange(of: destination) { ActionRouter.shared.mediaDestinationChanged() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            running = MediaTarget.running()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            running = MediaTarget.running()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            running = MediaTarget.running()
            if !requesting { Task { await refresh() } }
        }
    }

    private func refresh() async {
        access = nil
        guard let target else { return }
        let result = await transport.access(target, prompt: false)
        if !Task.isCancelled, target == self.target { access = result }
    }
}
