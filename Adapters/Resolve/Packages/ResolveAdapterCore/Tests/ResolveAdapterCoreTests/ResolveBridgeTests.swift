import Foundation
@testable import ResolveAdapterCore
import Testing

struct ResolveBridgeTests {
    @Test func unresponsiveBridgeTimesOut() async throws {
        let scriptURL = try #require(Bundle.module.url(forResource: "silent_bridge", withExtension: "py"))
        let bridge = ResolveBridge(
            scriptURL: scriptURL,
            requestTimeout: .milliseconds(25)
        )

        await #expect(throws: ResolveBridge.BridgeError.timedOut) {
            try await bridge.probe()
        }
        await bridge.stop()
    }
}
