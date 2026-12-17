import AppKit
import ApplicationServices

/// Apple Event replies and Automation prompts can block. Keep them off the cooperative pool.
actor AppleEventTransport: MediaTransport {
    private let queue = DispatchSerialQueue(label: "d.iota.Dial.media")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    func access(_ target: MediaTarget, prompt: Bool) -> MediaAccess {
        guard let player = try? Player(target), let address = player.address.aeDesc else { return .unavailable }
        let result = withExtendedLifetime(player) {
            AEDeterminePermissionToAutomateTarget(address, OSType(typeWildCard), OSType(typeWildCard), prompt)
        }
        switch Int(result) {
        case 0: return .granted
        case errAEEventNotPermitted: return .denied
        case errAEEventWouldRequireUserConsent: return .needsRequest
        default: return .unavailable
        }
    }

    func snapshot(_ target: MediaTarget) throws -> PlaybackState {
        try Player(target).snapshot()
    }

    func seek(_ position: Double, itemID: String, on target: MediaTarget) throws -> PlaybackState {
        let player = try Player(target)
        let item = try player.item()
        guard item.id == itemID else { throw MediaFailure.itemChanged }
        guard position.isFinite, position >= 0, position <= item.duration else { throw MediaFailure.unsupported }
        try player.send("core", "setd", object: item.time, value: .init(double: position))
        let result = try player.state(of: item)
        guard abs(result.position - position) <= 0.5 else { throw MediaFailure.timedOut }
        return result
    }

    func send(_ command: MediaCommand, to target: MediaTarget) throws {
        let player = try Player(target)
        switch target.player {
        case .music:
            switch command {
            case .toggle: try player.send("hook", "PlPs")
            case .next: try player.send("hook", "Next")
            case .previous: try player.send("hook", "Prev")
            }
        case .quickTime:
            guard command == .toggle else { throw MediaFailure.unsupported }
            let document = try player.document(windowID: player.frontWindowID())
            let playing = try player.playing(document: document)
            try player.send("MVWR", playing ? "paus" : "play", object: document)
        }
    }
}

private typealias Descriptor = NSAppleEventDescriptor

private struct Player {
    let target: MediaTarget
    let address: Descriptor

    init(_ target: MediaTarget) throws {
        try Task.checkCancellation()
        guard target.pid > 0, let app = NSRunningApplication(processIdentifier: target.pid),
              !app.isTerminated, app.bundleIdentifier == target.player.rawValue else { throw MediaFailure.unavailable }
        self.target = target
        self.address = Descriptor(processIdentifier: target.pid)
    }

    struct Item {
        let id: String
        let duration: Double
        let time: Descriptor
        let document: Descriptor?
    }

    func snapshot() throws -> PlaybackState { try state(of: item()) }

    func item() throws -> Item {
        switch target.player {
        case .music:
            let track = try Descriptor.property("pTrk")
            let duration = try number(.property("pDur", of: track))
            guard duration > 0 else { throw MediaFailure.unsupported }
            return try Item(id: musicID(), duration: duration, time: .property("pPos"), document: nil)
        case .quickTime:
            let id = try frontWindowID()
            let document = try document(windowID: id)
            let duration = try number(.property("durn", of: document))
            guard duration > 0 else { throw MediaFailure.unsupported }
            return try Item(id: String(id), duration: duration, time: .property("time", of: document), document: document)
        }
    }

    func state(of item: Item) throws -> PlaybackState {
        let position = try number(item.time)
        let isPlaying = try playing(document: item.document)
        let currentID = try target.player == .music ? musicID() : String(frontWindowID())
        guard item.id == currentID else { throw MediaFailure.itemChanged }
        return PlaybackState(
            itemID: item.id,
            position: min(item.duration, max(0, position)),
            duration: item.duration,
            isPlaying: isPlaying
        )
    }

    private func musicID() throws -> String {
        let value = try read(.property("pPIS", of: .property("pTrk")))
        guard let id = value.stringValue, !id.isEmpty else { throw MediaFailure.unavailable }
        return id
    }

    func frontWindowID() throws -> Int32 {
        let window = try Descriptor.object("cwin", form: formAbsolutePosition, key: .init(int32: 1))
        let id = try read(.property("ID  ", of: window)).int32Value
        guard id != 0 else { throw MediaFailure.unavailable }
        return id
    }

    /// Bind the write itself to this window, not to the document that happens to be frontmost later.
    func document(windowID: Int32) throws -> Descriptor {
        let window = try Descriptor.object("cwin", form: formUniqueID, key: .init(int32: windowID))
        return try .property("docu", of: window)
    }

    func playing(document: Descriptor?) throws -> Bool {
        if let document { return try read(.property("play", of: document)).booleanValue }
        switch try read(.property("pPlS")).enumCodeValue {
        case code("kPSP"), code("kPSF"), code("kPSR"): return true
        case code("kPSS"), code("kPSp"): return false
        default: throw MediaFailure.unsupported
        }
    }

    private func number(_ object: Descriptor) throws -> Double {
        guard let number = try read(object).coerce(toDescriptorType: typeIEEE64BitFloatingPoint),
              number.doubleValue.isFinite else { throw MediaFailure.unsupported }
        return number.doubleValue
    }

    private func read(_ object: Descriptor) throws -> Descriptor {
        let reply = try send("core", "getd", object: object)
        guard let result = reply.paramDescriptor(forKeyword: keyDirectObject),
              result.descriptorType != typeNull,
              !(result.descriptorType == typeType && result.typeCodeValue == code("msng"))
        else { throw MediaFailure.unavailable }
        return result
    }

    @discardableResult
    func send(
        _ suite: StaticString,
        _ command: StaticString,
        object: Descriptor? = nil,
        value: Descriptor? = nil
    ) throws -> Descriptor {
        try Task.checkCancellation()
        let event = Descriptor(
            eventClass: code(suite),
            eventID: code(command),
            targetDescriptor: address,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        if let object { event.setParam(object, forKeyword: keyDirectObject) }
        if let value { event.setParam(value, forKeyword: keyAEData) }
        let options = NSAppleEventDescriptor.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
        do {
            let reply = try event.sendEvent(options: [options, .waitForReply, .neverInteract], timeout: 0.75)
            if let error = reply.paramDescriptor(forKeyword: keyErrorNumber), error.int32Value != noErr {
                throw Self.failure(error.int32Value)
            }
            return reply
        } catch let error as MediaFailure {
            throw error
        } catch {
            throw Self.failure(OSStatus((error as NSError).code))
        }
    }

    private static func failure(_ status: OSStatus) -> MediaFailure {
        switch Int(status) {
        case errAEEventNotPermitted, errAEEventWouldRequireUserConsent: .unauthorized
        case errAETimeout: .timedOut
        case errAEEventNotHandled, errAEWrongDataType, errAECoercionFail: .unsupported
        default: .unavailable
        }
    }
}

private extension NSAppleEventDescriptor {
    static func property(_ name: StaticString, of parent: Descriptor = .null()) throws -> Descriptor {
        try object("prop", form: formPropertyID, key: .init(typeCode: code(name)), parent: parent)
    }

    static func object(
        _ kind: StaticString,
        form: Int,
        key: Descriptor,
        parent: Descriptor = .null()
    ) throws -> Descriptor {
        let record = Descriptor.record()
        record.setDescriptor(.init(typeCode: code(kind)), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(.init(enumCode: OSType(form)), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(key, forKeyword: AEKeyword(keyAEKeyData))
        record.setDescriptor(parent, forKeyword: AEKeyword(keyAEContainer))
        guard let result = record.coerce(toDescriptorType: typeObjectSpecifier) else { throw MediaFailure.unsupported }
        return result
    }
}

private func code(_ literal: StaticString) -> OSType {
    precondition(literal.utf8CodeUnitCount == 4)
    return literal.withUTF8Buffer { $0.reduce(0) { $0 << 8 | OSType($1) } }
}
