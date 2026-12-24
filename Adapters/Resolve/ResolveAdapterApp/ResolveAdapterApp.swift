import AppKit
import Luminare
import ResolveAdapterCore
import SwiftUI

@main
struct ResolveAdapterApp: App {
    var body: some Scene {
        Window("Dial for DaVinci Resolve", id: "setup") {
            ResolveSetup()
                .frame(width: 468)
                .fixedSize(horizontal: false, vertical: true)
                .onOpenURL(perform: AdapterUpdates.handle)
        }
        .windowResizability(.contentSize)
        .commands { AdapterUpdateCommands() }
    }
}

private struct ResolveSetup: View {
    @State private var process: Process?
    @State private var ready = false
    @State private var checking = false
    @State private var message: String?

    var body: some View {
        LuminareForm {
            LuminareSection("DaVinci Resolve Studio") {
                Text("In Resolve Studio 21.1 or later, set Preferences → System → General → External scripting to Local. Open a timeline and keep this adapter running.")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                LuminareCompose("Local Bridge") {
                    if ready {
                        Text("Running")
                    } else if process != nil {
                        Text("Starting…")
                    } else {
                        Text("Stopped").foregroundStyle(.secondary)
                    }
                }
                if process == nil {
                    Button("Start Bridge", action: start)
                } else {
                    Button("Test Connection") {
                        if let process { Task { await check(process) } }
                    }
                    .disabled(!ready || checking)
                    Button("Stop Bridge", action: stop)
                }
            }
            if let message {
                Text(verbatim: message)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("In Dial, enable Dial for DaVinci Resolve under Adapters, then add Timeline under Actions.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .onDisappear(perform: stop)
    }

    private func start() {
        let python = URL(filePath: "/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Applications/ResolvePython")
        guard FileManager.default.isExecutableFile(atPath: python.path) else {
            message = String(localized: "ResolvePython not found. Install Resolve Studio 21.1 or later in Applications.")
            return
        }
        guard let script = Bundle.main.url(forResource: "server", withExtension: "py", subdirectory: "Bridge") else {
            message = String(localized: "The Resolve bridge is missing. Reinstall the adapter.")
            return
        }
        let worker = Process()
        let output = Pipe()
        worker.executableURL = python
        worker.arguments = ["-B", "-E", "-s", script.path]
        worker.standardInput = Pipe()
        worker.standardOutput = output
        worker.terminationHandler = { worker in
            Task { @MainActor in
                guard worker === process else { return }
                stop()
                message = String(localized: "The bridge stopped. Check that no other copy is running and restart it.")
            }
        }
        do {
            try worker.run()
        } catch {
            message = error.localizedDescription
            return
        }
        process = worker
        message = nil
        Task {
            do {
                for try await line in output.fileHandleForReading.bytes.lines {
                    guard process === worker else { return }
                    if line == "dial:ready" {
                        ready = true
                        await check(worker)
                    }
                }
            } catch {
                guard process === worker else { return }
                stop()
                message = error.localizedDescription
            }
        }
    }

    private func check(_ worker: Process) async {
        checking = true
        message = nil
        let result: String
        do {
            let snapshot = try await ResolveBridge().send(.status)
            result = String(localized: "Connected · \(snapshot.timecode) · \(snapshot.fps) fps")
        } catch {
            result = error.localizedDescription
        }
        guard worker === process else { return }
        checking = false
        message = result
    }

    private func stop() {
        let worker = process
        process = nil
        ready = false
        checking = false
        message = nil
        if let worker, worker.isRunning { worker.terminate() }
    }
}
