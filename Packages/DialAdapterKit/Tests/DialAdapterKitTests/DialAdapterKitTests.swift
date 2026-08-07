@testable import DialAdapterKit
import Testing

@Test func protocolVersionStartsAtOne() {
    #expect(DialAdapterKit.protocolVersion == 1)
}
