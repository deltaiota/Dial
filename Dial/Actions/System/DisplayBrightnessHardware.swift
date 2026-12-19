import AppleSiliconDDC
import CoreGraphics
import Dispatch
import Foundation

nonisolated struct BrightnessLevel: Sendable, Equatable {
    let display: BrightnessDisplay
    var value: Double
}

nonisolated struct DDCLuminance {
    let current: UInt16
    let maximum: UInt16

    init?(current: UInt16, maximum: UInt16) {
        guard maximum > 0, current <= maximum else { return nil }
        self.current = current
        self.maximum = maximum
    }

    var normalized: Double { Double(current) / Double(maximum) }

    func applying(_ value: Double) -> Self? {
        guard value.isFinite else { return nil }
        let next = UInt16((min(1, max(0, value)) * Double(maximum)).rounded())
        return Self(current: next, maximum: maximum)
    }
}

protocol BrightnessHardware: Actor {
    func open(_ displays: [BrightnessDisplay]) -> [BrightnessLevel]
    func write(_ levels: [BrightnessLevel]) async -> Set<UUID>
    func readback() -> [BrightnessLevel]
}

/// IOAVService calls sleep between I²C packets. Keep them off both the UI and the cooperative pool.
actor DisplayBrightnessHardware: BrightnessHardware {
    private let queue = DispatchSerialQueue(label: "d.iota.Dial.DisplayBrightness", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private enum Endpoint {
        case native(SystemBrightnessOutput)
        case ddc(AppleSiliconDDC.IOregService, DDCLuminance)
    }

    private struct Channel {
        let display: BrightnessDisplay
        var endpoint: Endpoint
        var lastValue: Double
    }

    private var channels: [UUID: Channel] = [:]
    private var services: [AppleSiliconDDC.IOregService] = []
    private var topology: [BrightnessDisplay] = []

    func invalidate() {
        services.removeAll()
        channels.removeAll()
        topology.removeAll()
    }

    func open(_ displays: [BrightnessDisplay]) -> [BrightnessLevel] {
        channels.removeAll(keepingCapacity: true)
        if topology != displays {
            topology = displays
            services.removeAll()
        }
        var levels: [BrightnessLevel] = []
        for display in displays where !Task.isCancelled && display.isCurrent {
            guard displays.count(where: { $0.uuid == display.uuid }) == 1 else { continue }
            let native = SystemBrightnessOutput(id: display.id)
            let channel: Channel
            if let value = native.brightness {
                channel = Channel(display: display, endpoint: .native(native), lastValue: Double(value))
            } else {
                guard !display.isBuiltIn, let service = service(for: display),
                      let response = Self.readDDC(service), display.isCurrent else {
                    services.removeAll()
                    continue
                }
                channel = Channel(display: display, endpoint: .ddc(service, response), lastValue: response.normalized)
            }
            channels[display.uuid] = channel
            levels.append(.init(display: display, value: channel.lastValue))
        }
        return levels
    }

    func write(_ levels: [BrightnessLevel]) -> Set<UUID> {
        var failed: Set<UUID> = []
        for level in levels {
            if Task.isCancelled { break }
            let key = level.display.uuid
            guard var channel = channels[key], channel.display == level.display, level.display.isCurrent,
                  Self.send(level.value, to: &channel) else {
                channels[key] = nil
                services.removeAll()
                failed.insert(key)
                continue
            }
            channels[key] = channel
        }
        return failed
    }

    func readback() -> [BrightnessLevel] {
        channels.values.compactMap { channel in
            guard !Task.isCancelled, channel.display.isCurrent else { return nil }
            let measured: Double? = switch channel.endpoint {
            case let .native(output): output.brightness.map(Double.init)
            case let .ddc(service, _): Self.readDDC(service)?.normalized
            }
            guard let measured, channel.display.isCurrent else { return nil }
            return BrightnessLevel(display: channel.display, value: measured)
        }
    }

    private static func send(_ value: Double, to channel: inout Channel) -> Bool {
        switch channel.endpoint {
        case let .native(output):
            if Float(channel.lastValue) == Float(value) { return true }
            guard output.setBrightness(Float(value)) else { return false }
            channel.lastValue = value
        case let .ddc(service, previous):
            guard let next = previous.applying(value) else { return false }
            if next.current == previous.current { return true }
            guard AppleSiliconDDC.write(
                service: service.service, command: 0x10, value: next.current, numOfWriteCycles: 2, numOfRetryAttemps: 0
            ) else { return false }
            channel.endpoint = .ddc(service, next)
        }
        return true
    }

    private static func readDDC(_ service: AppleSiliconDDC.IOregService) -> DDCLuminance? {
        // Some panels return a NULL message after a single request, even with a longer wait.
        guard let reply = AppleSiliconDDC.read(
            service: service.service, command: 0x10, numOfWriteCycles: 2, numOfRetryAttemps: 1
        ) else { return nil }
        return DDCLuminance(current: reply.current, maximum: reply.max)
    }

    private func service(for display: BrightnessDisplay) -> AppleSiliconDDC.IOregService? {
        guard AppleSiliconDDC.isArm64, let path = Self.displayLocation(display.id) else { return nil }
        if services.isEmpty { services = AppleSiliconDDC.getIoregServicesForMatching() }
        // CG and IOKit may enumerate identical displays in opposite orders. Never match by index or name.
        let matches = services.filter { $0.location == "External" && $0.ioDisplayLocation == path && $0.service != nil }
        guard matches.count == 1, let service = matches.first,
              let attributes = service.displayAttributes?["ProductAttributes"] as? [String: Any],
              (attributes["LegacyManufacturerID"] as? NSNumber)?.uint32Value == CGDisplayVendorNumber(display.id),
              (attributes["ProductID"] as? NSNumber)?.uint32Value == CGDisplayModelNumber(display.id)
        else { return nil }
        return service
    }

    private static func displayLocation(_ id: CGDirectDisplayID) -> String? {
        typealias Info = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
        guard let handle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY) else { return nil }
        defer { dlclose(handle) }
        guard let symbol = dlsym(handle, "CoreDisplay_DisplayCreateInfoDictionary"),
              let info = unsafeBitCast(symbol, to: Info.self)(id)?.takeRetainedValue() as? [String: Any]
        else { return nil }
        return info["IODisplayLocation"] as? String
    }
}
