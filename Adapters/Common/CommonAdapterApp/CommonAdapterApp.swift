import CommonAdapterCore
import DialAdapterKit
import SFSafeSymbols
import SwiftUI

@main
struct CommonAdapterApp: App {
    var body: some Scene {
        Window("The Phonebook", id: "setup") {
            Form {
                Section {
                    ForEach(CommonAdapterHandler.metadata.actions) { action in
                        LabeledContent {
                            Text(verbatim: action.description ?? "")
                        } label: {
                            Label {
                                Text(verbatim: action.name)
                            } icon: {
                                Image(systemSymbol: action.symbol)
                            }
                        }
                    }
                } header: {
                    Text("In Dial, enable The Phonebook under Adapters → Manage Adapters, then add the actions you want under Actions.")
                        .fixedSize(horizontal: false, vertical: true)
                } footer: {
                    if #available(macOS 27, *) {
                        Text("Shortcuts require System & App Protection Override for Dial and work in apps that support them.")
                    } else {
                        Text("Shortcuts require Accessibility access for Dial and work in apps that support them.")
                    }
                }
            }
            .formStyle(.grouped)
            .frame(width: 460, height: 360)
            .onOpenURL(perform: AdapterUpdates.handle)
        }
        .windowResizability(.contentSize)
        .commands { AdapterUpdateCommands() }
    }
}
