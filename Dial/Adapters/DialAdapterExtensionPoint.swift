import ExtensionFoundation

@available(macOS 26.0, *)
extension AppExtensionPoint {
    @Definition
    static var dialAdapter: AppExtensionPoint {
        Name("adapter")
        UserInterface(false)
        Scope(restriction: .none)
    }
}
