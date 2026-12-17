import CoreHID
import Foundation
import IOKit.hid

struct SimulatorError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        self.errorDescription = message
    }
}

actor VirtualDial: HIDVirtualDeviceDelegate {
    static let serial = "DIAL-SIMULATOR"

    /// One button + padding and a signed relative dial. The two vendor reports carry Dial's
    /// subdivision settings and haptic commands. All lengths exclude the leading report ID.
    static let descriptor = Data([
        0x05, 0x01, 0x09, 0x37, 0xA1, 0x01, 0x85, 0x01,
        0x05, 0x09, 0x09, 0x01, 0x15, 0x00, 0x25, 0x01,
        0x75, 0x01, 0x95, 0x01, 0x81, 0x02, 0x75, 0x07, 0x81, 0x03,
        0x05, 0x01, 0x09, 0x37, 0x16, 0x00, 0x80, 0x26, 0xFF, 0x7F,
        0x75, 0x10, 0x81, 0x06,
        0x06, 0x00, 0xFF, 0x15, 0x00, 0x26, 0xFF, 0x00, 0x75, 0x08,
        0x19, 0x01, 0x29, 0x07, 0x95, 0x07, 0xB1, 0x02,
        0x19, 0x08, 0x29, 0x0B, 0x95, 0x04, 0x91, 0x02, 0xC0
    ])

    static func ensureNoOtherDial() throws {
        let match: [String: Any] = [
            kIOProviderClassKey: kIOHIDDeviceKey,
            kIOPropertyMatchKey: [
                kIOHIDVendorIDKey: HIDDeviceManager.vendorID,
                kIOHIDProductIDKey: HIDDeviceManager.productID
            ]
        ]
        let existing = IOServiceGetMatchingService(kIOMainPortDefault, match as CFDictionary)
        if existing != IO_OBJECT_NULL {
            IOObjectRelease(existing)
            throw SimulatorError("Disconnect the other Surface Dial before starting a simulator.")
        }
    }

    static func connect(delegate: VirtualDial) async throws -> HIDVirtualDevice {
        let properties = HIDVirtualDevice.Properties(
            descriptor: descriptor,
            vendorID: UInt32(HIDDeviceManager.vendorID),
            productID: UInt32(HIDDeviceManager.productID),
            transport: .virtual,
            product: "Surface Dial Simulator",
            manufacturer: "Dial",
            serialNumber: serial
        )
        guard let device = HIDVirtualDevice(properties: properties) else {
            throw SimulatorError("CoreHID could not create the device. Check Virtual HID authorization and signing.")
        }
        await device.activate(delegate: delegate)
        return device
    }

    private var feature = Data(HIDDeviceManager.rotationReport)
    private var output = Data(HIDDeviceManager.outputReport(mode: .none, repetitions: 1))
    private var button: UInt8 = 0
    private let events: AsyncStream<Event>.Continuation

    enum Event: Sendable {
        case configured
        case output(Data)
        case host(HIDDeviceManager.Event)
    }

    init(events: AsyncStream<Event>.Continuation) {
        self.events = events
    }

    func send(_ data: Data, to device: HIDVirtualDevice) async throws {
        button = data[1]
        try await device.dispatchInputReport(data: data, timestamp: .now)
    }

    func hidVirtualDevice(
        _ device: HIDVirtualDevice,
        receivedSetReportRequestOfType type: HIDReportType,
        id: HIDReportID?,
        data: Data
    ) async throws {
        guard id?.rawValue == 1, data.first == 1 else { throw SimulatorError("Unexpected report ID") }
        switch type {
        case .feature where data.count == feature.count:
            feature = data
            print("feature \(Array(data))")
            if data == Data(HIDDeviceManager.rotationReport) { events.yield(.configured) }
        case .output where data.count == output.count:
            output = data
            print("output \(Array(data))")
            events.yield(.output(data))
        default:
            throw SimulatorError("Unexpected \(type) report: \(Array(data))")
        }
    }

    func hidVirtualDevice(
        _ device: HIDVirtualDevice,
        receivedGetReportRequestOfType type: HIDReportType,
        id: HIDReportID?,
        maxSize: Int
    ) async throws -> Data {
        let data: Data = switch type {
        case .input: Data([1, button, 0, 0])
        case .feature: feature
        case .output: output
        @unknown default: throw SimulatorError("Unknown report type")
        }
        guard id?.rawValue == 1, data.count <= maxSize else { throw SimulatorError("Invalid report request") }
        return data
    }
}
