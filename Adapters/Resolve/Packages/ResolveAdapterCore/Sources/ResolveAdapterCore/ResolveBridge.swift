import Foundation

public actor ResolveBridge {
    public enum BridgeError: Error, Equatable {
        case unavailable(String)
        case processExited
        case invalidResponse
        case timedOut
    }

    private struct Request: Encodable {
        let id: Int
        let command: String
        let timecode: String?
    }

    private struct ResponseHeader: Decodable {
        let id: Int?
        let ok: Bool
        let error: String?
    }

    private struct Response<Result: Decodable>: Decodable {
        let id: Int?
        let ok: Bool
        let result: Result?
        let error: String?
    }

    private struct PendingRequest {
        let continuation: CheckedContinuation<Data, Error>
        let timeoutTask: Task<Void, Never>
    }

    private let scriptURL: URL
    private let requestTimeout: Duration
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private var process: Process?
    private var inputHandle: FileHandle?
    private var outputHandle: FileHandle?
    private var nextRequestID = 1
    private var pending: [Int: PendingRequest] = [:]
    private var outputBuffer = Data()

    public init(
        scriptURL: URL,
        requestTimeout: Duration = .seconds(3)
    ) {
        self.scriptURL = scriptURL
        self.requestTimeout = requestTimeout
    }

    deinit {
        process?.terminate()
    }

    public func start() throws {
        guard process == nil else { return }
        guard FileManager.default.fileExists(atPath: "/usr/bin/python3") else {
            throw BridgeError.unavailable("Python 3 is not installed")
        }
        guard FileManager.default.fileExists(atPath: scriptURL.path) else {
            throw BridgeError.unavailable("Resolve bridge script is missing")
        }

        let process = Process()
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()

        process.executableURL = URL(filePath: "/usr/bin/python3")
        process.arguments = [scriptURL.path]
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        var environment = ProcessInfo.processInfo.environment
        environment["RESOLVE_SCRIPT_API"] = "/Library/Application Support/Blackmagic Design/DaVinci Resolve/Developer/Scripting"
        environment["RESOLVE_SCRIPT_LIB"] = "/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Libraries/Fusion/fusionscript.so"
        process.environment = environment
        process.terminationHandler = { [weak self] _ in
            Task { await self?.processDidExit() }
        }

        outputPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { await self?.received(data) }
        }

        try process.run()
        self.process = process
        inputHandle = inputPipe.fileHandleForWriting
        outputHandle = outputPipe.fileHandleForReading
    }

    public func stop() {
        outputHandle?.readabilityHandler = nil
        inputHandle?.closeFile()
        outputHandle?.closeFile()
        process?.terminate()
        process = nil
        inputHandle = nil
        outputHandle = nil
        completePending(with: BridgeError.processExited)
    }

    public func timelineState() async throws -> ResolveTimelineState {
        try await request(command: "state", result: ResolveTimelineState.self)
    }

    public func probe() async throws -> ResolveTimelineState {
        try await request(command: "probe", result: ResolveTimelineState.self)
    }

    public func setTimecode(_ timecode: String) async throws -> ResolveSetTimecodeResult {
        try await request(
            command: "setTimecode",
            timecode: timecode,
            result: ResolveSetTimecodeResult.self
        )
    }

    private func request<Result: Decodable & Sendable>(
        command: String,
        timecode: String? = nil,
        result: Result.Type
    ) async throws -> Result {
        if process == nil {
            try start()
        }
        guard let inputHandle else { throw BridgeError.processExited }

        let requestID = nextRequestID
        nextRequestID += 1
        var data = try encoder.encode(Request(id: requestID, command: command, timecode: timecode))
        data.append(0x0A)

        let requestTimeout = requestTimeout
        let responseData: Data = try await withCheckedThrowingContinuation { continuation in
            let timeoutTask = Task { [weak self, requestTimeout] in
                try? await Task.sleep(for: requestTimeout)
                guard !Task.isCancelled else { return }
                await self?.requestTimedOut(requestID)
            }
            pending[requestID] = PendingRequest(
                continuation: continuation,
                timeoutTask: timeoutTask
            )
            do {
                try inputHandle.write(contentsOf: data)
            } catch {
                let request = pending.removeValue(forKey: requestID)
                request?.timeoutTask.cancel()
                request?.continuation.resume(throwing: error)
            }
        }

        let response = try decoder.decode(Response<Result>.self, from: responseData)
        guard response.ok, let value = response.result else {
            throw BridgeError.unavailable(response.error ?? "Resolve bridge request failed")
        }
        return value
    }

    private func received(_ data: Data) {
        outputBuffer.append(data)
        while let newline = outputBuffer.firstIndex(of: 0x0A) {
            let line = outputBuffer[..<newline]
            outputBuffer.removeSubrange(...newline)
            handleLine(Data(line))
        }
    }

    private func handleLine(_ data: Data) {
        guard let header = try? decoder.decode(ResponseHeader.self, from: data),
              let id = header.id,
              let request = pending.removeValue(forKey: id)
        else {
            return
        }

        request.timeoutTask.cancel()
        if header.ok {
            request.continuation.resume(returning: data)
        } else {
            request.continuation.resume(throwing: BridgeError.unavailable(header.error ?? "Resolve bridge request failed"))
        }
    }

    private func processDidExit() {
        outputHandle?.readabilityHandler = nil
        process = nil
        inputHandle = nil
        outputHandle = nil
        completePending(with: BridgeError.processExited)
    }

    private func requestTimedOut(_ id: Int) {
        guard let request = pending.removeValue(forKey: id) else { return }
        request.continuation.resume(throwing: BridgeError.timedOut)
    }

    private func completePending(with error: Error) {
        let requests = pending.values
        pending.removeAll()
        for request in requests {
            request.timeoutTask.cancel()
            request.continuation.resume(throwing: error)
        }
    }
}
