import AppKit
import LaunchAtLogin
import TranslateKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var previousInstanceExit: DispatchSourceProcess?
    private var started = false

    func applicationDidFinishLaunching(_: Notification) {
        #if DEBUG
            // Canvas launches a second copy while the real app may still own the dial.
            guard !DialApp.isPreviewHost, !DialApp.isTestHost else { return }
            if CommandLine.arguments.contains("--dial-adapters") {
                Task { await AdapterInspector.run() }
                return
            }
            if let index = CommandLine.arguments.firstIndex(of: "--dial-replay") {
                let argument = CommandLine.arguments.dropFirst(index + 1).first ?? ""
                Task { await DialInputReplay.runCommand(argument) }
                return
            }
        #endif
        installWindowCommands()
        startWhenAvailable(atLogin: LaunchAtLogin.wasLaunchedAtLogin)
    }

    func installWindowCommands() {
        let menu = NSApp.mainMenu ?? NSMenu()
        let commands = NSMenu(title: "Dial")
        func add(_ title: String, _ action: Selector, _ key: String) {
            guard !menu.items.contains(where: { item in
                item.submenu?.items.contains { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == .command } == true
            }) else { return }
            commands.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        add(String(localized: "Close Window"), #selector(NSWindow.performClose(_:)), "w")
        add(String(localized: "Quit Dial"), #selector(NSApplication.terminate(_:)), "q")
        guard !commands.items.isEmpty else { return }
        let item = NSMenuItem()
        item.submenu = commands
        menu.addItem(item)
        NSApp.mainMenu = menu
    }

    private func startWhenAvailable(atLogin: Bool, excluding exitedPID: pid_t? = nil) {
        let current = NSRunningApplication.current
        if let identifier = current.bundleIdentifier,
           let previous = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first(where: {
               $0 != current && $0.processIdentifier != exitedPID && !$0.isTerminated &&
                   ($0.launchDate ?? .distantPast) < (current.launchDate ?? .distantFuture)
           }) {
            if atLogin {
                NSApp.terminate(nil)
                return
            }
            let alert = NSAlert()
            alert.messageText = #tk("Dial is already running")
            alert.informativeText = #tk("Only one copy can receive Surface Dial input. Quit the other copy and use this one?")
            alert.addButton(withTitle: #tk("Switch to This Copy"))
            alert.addButton(withTitle: #tk("Keep Running Copy"))
            NSApp.activate()
            let response = alert.runModal()
            let pid = previous.processIdentifier
            if previous.isTerminated { return startWhenAvailable(atLogin: atLogin, excluding: pid) }
            guard response == .alertFirstButtonReturn else {
                previous.activate()
                NSApp.terminate(nil)
                return
            }

            // Launch Services can still list the old copy when its process exits.
            let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
            previousInstanceExit = exit
            exit.setEventHandler { [weak self] in
                self?.previousInstanceExit = nil
                self?.startWhenAvailable(atLogin: atLogin, excluding: pid)
            }
            exit.activate()
            if !previous.terminate(), !previous.isTerminated {
                exit.cancel()
                previousInstanceExit = nil
                previous.activate()
                NSApp.terminate(nil)
            }
            return
        }

        started = true
        #if DEBUG
            if CommandLine.arguments.contains("--dial-simulator") {
                SurfaceDialDevice.shared.useSimulator = true
            }
        #endif
        let setup = OnboardingWindowManager.shared
        let needsSetup = !atLogin && setup.needsSetup()
        DialController.shared.start()
        DialMenuController.shared.start()
        AdapterRegistry.shared.didUpdate = {
            ActionRouter.shared.reloadActions()
        }
        AdapterRegistry.shared.start()
        #if DEBUG
            if HIDDeviceManager.inspectionResolution != nil {
                DialInputInspectorController.shared.show()
                return
            }
            if CommandLine.arguments.contains("--dial-onboarding") {
                OnboardingWindowManager.shared.show()
                return
            }
        #endif
        if needsSetup {
            setup.show()
        } else if !atLogin {
            SettingsWindowManager.shared.show()
        }
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        guard started else { return false }
        #if DEBUG
            if HIDDeviceManager.inspectionResolution != nil {
                DialInputInspectorController.shared.show()
                return true
            }
        #endif
        if OnboardingWindowManager.shared.isPresented {
            OnboardingWindowManager.shared.show()
        } else {
            SettingsWindowManager.shared.show()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_: Notification) {
        guard started else { return }
        DialController.shared.stop()
        DialMenuController.shared.stop()
        AdapterRegistry.shared.stop()
    }
}
