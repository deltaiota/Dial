import AppKit
@testable import Dial
import SwiftUI
import Testing

@MainActor
struct SettingsPreviewAppearanceTests {
    @Test func activePreviewUsesThemeStyle() {
        #expect(SettingsPreviewAppearance.colorOverride(appearsActive: true) == nil)
    }

    @Test func inactivePreviewUsesSystemDisabledGrey() {
        let expected = Color(nsColor: .disabledControlTextColor)
        #expect(SettingsPreviewAppearance.colorOverride(appearsActive: false) == expected)
    }
}
