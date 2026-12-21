#if DEBUG
    import DialAdapterKit
    import Foundation

    @MainActor
    enum AdapterInspector {
        static func run() async {
            let registry = AdapterRegistry.shared
            let updates = AsyncStream<Void>.makeStream()
            registry.didUpdate = { updates.continuation.yield(()) }
            registry.start()
            let timeout = Task {
                try await Task.sleep(for: .seconds(8))
                updates.continuation.finish()
            }
            var received = false
            for await _ in updates.stream {
                received = true
                break
            }
            timeout.cancel()
            updates.continuation.finish()
            registry.didUpdate = nil
            for adapter in registry.adapters {
                let actions = adapter.metadata?.actions.map { "\($0.id): \($0.name)" }.joined(separator: ", ") ?? ""
                print("\(adapter.id): \(adapter.state) [\(actions)]")
            }
            if registry.adapters.isEmpty { print(received ? "No enabled adapters" : "Discovery timed out") }
            let succeeded = received && registry.adapters.allSatisfy { $0.state == .ready }
            registry.stop()
            exit(succeeded ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }
#endif
