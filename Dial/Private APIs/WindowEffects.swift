import AppKit
import Darwin

@MainActor
enum WindowEffects {
    private typealias DefaultConnection = @convention(c) () -> UInt32
    private typealias SetBackgroundBlur = @convention(c) (UInt32, UInt32, Int32) -> Int32

    private static let skyLight = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        RTLD_LAZY | RTLD_LOCAL
    )

    static func setBackgroundBlur(_ radius: Int, on window: NSWindow) {
        guard let skyLight,
              let defaultConnectionSymbol = dlsym(skyLight, "SLSDefaultConnectionForThread"),
              let setBlurSymbol = dlsym(skyLight, "SLSSetWindowBackgroundBlurRadius")
        else {
            return
        }

        let defaultConnection = unsafeBitCast(defaultConnectionSymbol, to: DefaultConnection.self)
        let setBlur = unsafeBitCast(setBlurSymbol, to: SetBackgroundBlur.self)
        _ = setBlur(defaultConnection(), UInt32(window.windowNumber), Int32(radius))
    }
}
