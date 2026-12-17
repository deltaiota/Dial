#if DEBUG
    import Darwin
    import Foundation

    /// All callbacks, writes and close operations run on the owner's serial queue.
    final class DialSimulatorIPC: @unchecked Sendable {
        static let endpoint = FileManager.default.temporaryDirectory.appendingPathComponent("d.iota.Dial.v1.sock")
        static let cancelInput = Data([2])
        private let source: DispatchSourceRead
        private var pending = Data()
        private var isClosed = false
        private var onClose: (() -> Void)?
        private var onPacket: ((Data) -> Void)?

        private init(descriptor: Int32, queue: DispatchQueue) {
            var enabled: Int32 = 1
            setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout.size(ofValue: enabled)))
            _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
            self.source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setCancelHandler { Darwin.close(descriptor) }
            source.setEventHandler { [weak self] in self?.readAvailable() }
            source.activate()
        }

        static func connect(to url: URL = endpoint, queue: DispatchQueue = .main) throws -> DialSimulatorIPC {
            let descriptor = try open(url: url, listening: false)
            return DialSimulatorIPC(descriptor: descriptor, queue: queue)
        }

        func receive(packet: @escaping (Data) -> Void, closed: @escaping () -> Void) {
            onPacket = packet
            onClose = closed
        }

        @discardableResult
        func send(_ data: Data) -> Bool {
            guard !isClosed, (1 ... 16).contains(data.count) else { return false }
            var frame = Data(capacity: data.count + 1)
            frame.append(UInt8(data.count))
            frame.append(data)
            let count = frame.withUnsafeBytes {
                Darwin.send(Int32(source.handle), $0.baseAddress, $0.count, MSG_DONTWAIT)
            }
            // Never leave a press active after dropping a frame, even under backpressure.
            guard count == frame.count else {
                close()
                return false
            }
            return true
        }

        func close() {
            guard !isClosed else { return }
            isClosed = true
            source.cancel()
            onPacket = nil
            let callback = onClose
            onClose = nil
            callback?()
        }

        deinit { source.cancel() }

        private func readAvailable() {
            var buffer = [UInt8](repeating: 0, count: 512)
            let length = recv(Int32(source.handle), &buffer, buffer.count, MSG_DONTWAIT)
            if length < 0, errno == EAGAIN || errno == EINTR { return }
            guard length > 0 else { return close() }
            pending.append(buffer, count: length)
            while !isClosed, let size = pending.first.map(Int.init) {
                guard (1 ... 16).contains(size) else { return close() }
                guard pending.count > size else { return }
                let packet = Data(pending.dropFirst().prefix(size))
                pending.removeFirst(size + 1)
                onPacket?(packet)
            }
        }

        final class Listener {
            private let source: DispatchSourceRead
            private let url: URL

            init(
                url: URL = DialSimulatorIPC.endpoint,
                queue: DispatchQueue,
                accept: @escaping (DialSimulatorIPC) -> Void
            ) throws {
                let descriptor = try DialSimulatorIPC.open(url: url, listening: true)
                self.url = url
                self.source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
                source.setCancelHandler { Darwin.close(descriptor) }
                source.setEventHandler { [weak self] in
                    guard let self, !source.isCancelled else { return }
                    let peer = Darwin.accept(descriptor, nil, nil)
                    guard peer >= 0 else { return }
                    var uid: uid_t = 0
                    var gid: gid_t = 0
                    guard getpeereid(peer, &uid, &gid) == 0, uid == geteuid() else {
                        Darwin.close(peer)
                        return
                    }
                    accept(DialSimulatorIPC(descriptor: peer, queue: queue))
                }
                source.activate()
            }

            deinit {
                source.cancel()
                unlink(url.path)
            }
        }

        private static func open(url: URL, listening: Bool) throws -> Int32 {
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            let path = url.path.utf8
            guard path.count < MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
            let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
            guard descriptor >= 0 else { throw POSIXError(.EMFILE) }
            _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
            _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
            do {
                let length = socklen_t(address.sun_len)
                try withUnsafePointer(to: &address) { pointer in
                    try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                        if listening {
                            // A crash leaves a filesystem entry, but a live listener must never be replaced.
                            if bind(descriptor, socketAddress, length) != 0 {
                                guard errno == EADDRINUSE, Darwin.connect(descriptor, socketAddress, length) < 0,
                                      errno == ECONNREFUSED, unlink(url.path) == 0,
                                      bind(descriptor, socketAddress, length) == 0
                                else { throw POSIXError(.EADDRINUSE) }
                            }
                            guard chmod(url.path, 0o600) == 0, listen(descriptor, 1) == 0 else {
                                unlink(url.path)
                                throw POSIXError(.EACCES)
                            }
                        } else if Darwin.connect(descriptor, socketAddress, length) != 0 {
                            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ECONNREFUSED)
                        }
                    }
                }
                return descriptor
            } catch {
                Darwin.close(descriptor)
                throw error
            }
        }
    }
#endif
