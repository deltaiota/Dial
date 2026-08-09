import AppKit
@testable import Dial
import SwiftUI
import Testing

@MainActor
struct SettingsPreviewAppearanceTests {
    @Test func activePreviewUsesThemeColor() {
        #expect(SettingsPreviewAppearance.accentColor(appearsActive: true, themeColor: .red) == .red)
    }

    @Test func inactivePreviewUsesSystemDisabledGrey() {
        let expected = Color(nsColor: .disabledControlTextColor)
        #expect(SettingsPreviewAppearance.accentColor(appearsActive: false, themeColor: .red) == expected)
    }
}
