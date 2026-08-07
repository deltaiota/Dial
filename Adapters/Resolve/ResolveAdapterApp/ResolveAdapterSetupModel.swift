import Foundation
import Observation
import ResolveAdapterCore

@MainActor
@Observable
final class ResolveAdapterSetupModel {
    enum Status: Equatable {
        case idle
        case checking
        case available(ResolveTimelineState)
        case unavailable(String)
    }

    private(set) var status: Status = .idle

    func probe() async {
        status = .checking
        guard let scriptURL = Bundle.main.url(forResource: "resolve_bridge", withExtension: "py") else {
            status = .unavailable("The Resolve bridge resource is missing.")
            return
        }

        let bridge = ResolveBridge(scriptURL: scriptURL)
        do {
            status = try await .available(bridge.probe())
            await bridge.stop()
        } catch {
            status = .unavailable(error.localizedDescription)
            await bridge.stop()
        }
    }
}
