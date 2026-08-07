import DialAdapterKit
import ExtensionFoundation
import Foundation

private struct TestAdapterConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: DialAdapterXPCProtocol.self)
        connection.exportedObject = TestAdapterService()
        connection.resume()
        return true
    }
}

@main
private final class TestAdapterExtension: AppExtension {
    var configuration: TestAdapterConfiguration {
        TestAdapterConfiguration()
    }

    @available(macOS 26.0, *)
    @AppExtensionPoint.Bind
    var boundExtensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "d.iota.Dial", name: "adapter")
    }

    required init() {}
}

private final class TestAdapterService: NSObject, DialAdapterXPCProtocol {
    private let codec = DialAdapterCodec()

    func send(_ requestData: Data, withReply reply: @escaping (Data) -> Void) {
        let response: DialAdapterResponse

        do {
            switch try codec.decodeRequest(requestData) {
            case .metadata:
                response = .metadata(
                    .init(
                        identifier: "d.iota.Dial.TestAdapter",
                        name: "Test Adapter",
                        version: "1.0",
                        supportedBundleIdentifiers: ["d.iota.Dial"],
                        actions: [
                            .init(
                                id: "echo",
                                name: "Echo",
                                symbolName: "waveform"
                            )
                        ]
                    )
                )
            case let .handle(event):
                response = .handled(
                    .init(
                        displayValue: event.delta.formatted(),
                        haptic: .detent
                    )
                )
            case .ping:
                response = .pong
            case .beginSession, .endSession:
                response = .acknowledged
            }
        } catch {
            response = .failure(
                .init(
                    code: "invalid-request",
                    message: error.localizedDescription,
                    isRecoverable: false
                )
            )
        }

        reply((try? codec.encode(response)) ?? Data())
    }
}
