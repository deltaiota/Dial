import Defaults
@testable import Dial
import Foundation
import Testing

struct DialActionTests {
    @Test func defaultActionIDsAreStableAndUnique() {
        let actions = SystemActionCatalog.defaults

        #expect(Set(actions.map(\.id)).count == actions.count)
        #expect(actions.first?.id == SystemActionCatalog.scrollID)
    }

    @Test func keyboardActionRoundTripsThroughCodable() throws {
        let action = DialAction(
            name: "Timeline",
            symbolName: "film.stack",
            kind: .keyboard(
                .init(
                    clockwise: .init(keyCode: 0x7C, modifiers: [.shift]),
                    counterclockwise: .init(keyCode: 0x7B)
                )
            )
        )

        let decoded = try JSONDecoder().decode(DialAction.self, from: JSONEncoder().encode(action))

        #expect(decoded == action)
    }
}
