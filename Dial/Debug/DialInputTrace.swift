#if DEBUG
    import CoreAudio
    import Foundation

    struct DialInputTrace: Codable, Equatable {
        struct Frame: Codable, Equatable {
            let offsetUS: UInt64
            let bytes: [UInt8]
            var unitsPerTurn: SurfaceDialReport.Resolution?

            func report(timestamp: UInt64 = 0) throws -> SurfaceDialReport {
                try SurfaceDialReportParser(resolution: unitsPerTurn ?? .degrees).parse(Data(bytes), timestamp: timestamp)
            }

            func simulatorPacket() throws -> Data {
                let input = try report()
                guard let ticks = Int16(exactly: input.rotationTenths) else { throw Failure.invalidTrace }
                if unitsPerTurn == .tenths, bytes.count == 4 || bytes.count == 9 { return input.bytes }
                var packet = Data([1, bytes[1], UInt8(truncatingIfNeeded: ticks), UInt8(truncatingIfNeeded: ticks >> 8)])
                if bytes.count == 9 { packet.append(contentsOf: bytes.dropFirst(4)) }
                return packet
            }
        }

        enum Failure: LocalizedError {
            case invalidTrace, missingRelease, tooLarge

            var errorDescription: String? {
                switch self {
                case .invalidTrace: String(localized: "Expected a version 1 Dial recording with ordered HID reports.")
                case .missingRelease: String(localized: "Release the dial before ending the recording.")
                case .tooLarge: String(localized: "Record up to 60,000 reports or 10 minutes of input.")
                }
            }
        }

        private static let maxFrames = 60000
        private static let maxOffsetUS: UInt64 = 600_000_000
        private let version: Int
        private(set) var frames: [Frame]

        init(frames: [Frame] = []) {
            self.version = 1
            self.frames = frames
        }

        static func load(_ url: URL) throws -> Self {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let limit = 8 * 1024 * 1024
            guard let data = try file.read(upToCount: limit + 1) else { throw Failure.invalidTrace }
            guard data.count <= limit else { throw Failure.tooLarge }
            let trace = try JSONDecoder().decode(Self.self, from: data)
            try trace.validate()
            return trace
        }

        func save(_ url: URL) throws {
            try validate()
            try JSONEncoder().encode(self).write(to: url, options: .atomic)
        }

        mutating func append(_ report: SurfaceDialReport, since start: UInt64) throws {
            guard report.timestamp >= start else { throw Failure.invalidTrace }
            let offset = AudioConvertHostTimeToNanos(report.timestamp - start) / 1000
            guard frames.count < Self.maxFrames, offset <= Self.maxOffsetUS else { throw Failure.tooLarge }
            guard offset >= frames.last?.offsetUS ?? 0 else { throw Failure.invalidTrace }
            frames.append(Frame(offsetUS: offset, bytes: Array(report.bytes), unitsPerTurn: report.resolution))
        }

        mutating func finishRecording() throws {
            guard let last = frames.last, last.bytes[1] & 1 != 0 else { return }
            while let frame = frames.last, frame.bytes[1] & 1 != 0 {
                frames.removeLast()
            }
            throw Failure.missingRelease
        }

        func validate() throws {
            guard version == 1, frames.first?.offsetUS == 0 else { throw Failure.invalidTrace }
            guard frames.count <= Self.maxFrames else { throw Failure.tooLarge }
            var lastOffset: UInt64 = 0
            for frame in frames {
                guard frame.offsetUS <= Self.maxOffsetUS else { throw Failure.tooLarge }
                guard frame.offsetUS >= lastOffset, (3 ... 16).contains(frame.bytes.count), frame.bytes[0] == 1
                else { throw Failure.invalidTrace }
                lastOffset = frame.offsetUS
            }
            guard let last = frames.last, last.bytes[1] & 1 == 0 else { throw Failure.missingRelease }
        }

        enum Sample: String, CaseIterable {
            case turn, doubleTap, pressTurn, menu

            var title: LocalizedStringResource {
                switch self {
                case .turn: "Turn"
                case .doubleTap: "Double tap"
                case .pressTurn: "Press and turn"
                case .menu: "Action menu"
                }
            }

            var trace: DialInputTrace {
                func report(_ milliseconds: UInt64, pressed: Bool = false, delta: Int16 = 0) -> Frame {
                    Frame(offsetUS: milliseconds * 1000, bytes: [
                        1, pressed ? 1 : 0, UInt8(truncatingIfNeeded: delta), UInt8(truncatingIfNeeded: delta >> 8)
                    ])
                }
                switch self {
                case .turn:
                    return .init(frames: (0 ..< 30).map { report(UInt64($0) * 16, delta: 3) })
                case .doubleTap:
                    return .init(frames: [
                        report(0, pressed: true), report(45), report(140, pressed: true), report(185)
                    ])
                case .pressTurn:
                    return .init(frames: [
                        report(0, pressed: true), report(60, pressed: true, delta: 45),
                        report(400, pressed: true, delta: 45), report(800, pressed: true, delta: -45), report(1200)
                    ])
                case .menu:
                    return .init(frames: [
                        report(0, pressed: true), report(45),
                        report(140, pressed: true), report(185),
                        report(240, delta: 45),
                        report(400, pressed: true), report(445)
                    ])
                }
            }
        }
    }
#endif
