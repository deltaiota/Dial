import Foundation

@objc public protocol DialAdapterXPCProtocol {
    func send(_ request: Data, withReply reply: @escaping (Data) -> Void)
}

public enum DialAdapterExtensionPoint {
    public static let identifier = "d.iota.Dial.adapter"
}
