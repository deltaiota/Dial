import CoreAudio

/// Only a live menu can trade angular precision for fewer Bluetooth reports.
struct HIDResolutionPolicy {
    typealias Resolution = SurfaceDialReport.Resolution

    private let fixed: Resolution?
    private var suspended = false
    private var menuActive = false
    private var windowStart: UInt64?
    private var lastMotion: UInt64?
    private var netTenths = 0
    private var travelTenths = 0
    private(set) var target: Resolution

    init(fixed: Resolution? = nil) {
        self.fixed = fixed
        self.target = fixed ?? .degrees
    }

    mutating func setMenuActive(_ active: Bool) {
        guard active != menuActive, fixed == nil, !suspended else { return }
        menuActive = active
        returnToFineScale()
    }

    mutating func suspendUntilReconnect() {
        setMenuActive(false)
        suspended = true
    }

    mutating func record(_ report: SurfaceDialReport, delayed: Bool) {
        guard menuActive else { return }
        guard report.buttonState == .pressed, !delayed else {
            setMenuActive(false)
            return
        }
        let time = report.timestamp
        guard time > 0 else { return }
        if let lastMotion, time < lastMotion || AudioConvertHostTimeToNanos(time - lastMotion) >= 180_000_000 {
            returnToFineScale()
        }
        if report.rotationDelta != 0 { lastMotion = time }
        guard let start = windowStart else {
            if report.rotationDelta != 0 { beginWindow(at: time) }
            return
        }
        guard time >= start else { return }

        updateWindow(report.rotationTenths, at: time, since: start)
    }

    private mutating func updateWindow(_ tenths: Int, at time: UInt64, since start: UInt64) {
        // BLE delivers multiple reports per event. Measure across batches, never between adjacent packets.
        netTenths += tenths
        travelTenths += abs(tenths)
        let elapsed = AudioConvertHostTimeToNanos(time - start)
        let fine = target == .degrees
        guard elapsed >= (fine ? 90_000_000 : 210_000_000) else { return }
        let seconds = Double(elapsed) / 1e9
        if fine {
            // A back-and-forth correction is not a sweep.
            if tenths != 0, Double(abs(netTenths)) / 10 >= 160 * seconds { target = .twoDegrees }
        } else if Double(travelTenths) / 10 <= 75 * seconds {
            target = .degrees
        }
        beginWindow(at: time)
    }

    private mutating func beginWindow(at time: UInt64) {
        windowStart = time
        netTenths = 0
        travelTenths = 0
    }

    private mutating func returnToFineScale() {
        target = .degrees
        windowStart = nil
        lastMotion = nil
    }
}
