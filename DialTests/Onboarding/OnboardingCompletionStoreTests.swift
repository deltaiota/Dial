@testable import Dial
import Foundation
import Testing

struct OnboardingCompletionStoreTests {
    @Test func cleanFirstRunPresentsUntilCompleted() throws {
        let domain = "d.iota.DialTests.onboarding.new.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.removePersistentDomain(forName: domain)
        let store = OnboardingCompletionStore(defaults: defaults, domainName: domain)

        #expect(store.prepareForLaunch())
        #expect(!store.isComplete)

        store.markComplete()

        #expect(store.isComplete)
        #expect(!store.prepareForLaunch())
    }

    @Test func appKitWindowStateDoesNotCountAsAnExistingInstallation() throws {
        let domain = "d.iota.DialTests.onboarding.appkit.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("frame", forKey: "NSWindow Frame Settings")
        let store = OnboardingCompletionStore(defaults: defaults, domainName: domain)

        #expect(store.prepareForLaunch())
        #expect(!store.isComplete)
    }

    @Test func existingInstallationIsMigratedWithoutPresenting() throws {
        let domain = "d.iota.DialTests.onboarding.existing.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(1.5, forKey: "dialMenuSensitivity")
        let store = OnboardingCompletionStore(defaults: defaults, domainName: domain)

        #expect(!store.prepareForLaunch())
        #expect(store.isComplete)
    }
}
