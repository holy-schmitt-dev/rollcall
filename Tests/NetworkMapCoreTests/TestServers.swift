import Darwin
import Foundation

private func loopback(port: UInt16 = 0) -> sockaddr_in {
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    return address
}

private func bindLoopback(_ descriptor: Int32) -> Int {
    var address = loopback()
    _ = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    var bound = sockaddr_in()
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &bound) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
    }
    return Int(UInt16(bigEndian: bound.sin_port))
}

/// A TCP server on 127.0.0.1. Each connection is handed to `handler` on its own thread and closed when it returns.
final class TestTCPServer: @unchecked Sendable {
    let port: Int
    private let listener: Int32
    private let lock = NSLock()
    private var accepted = 0

    var connections: Int { lock.withLock { accepted } }

    init(handler: @escaping @Sendable (Int32) -> Void) {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        self.listener = listener
        port = bindLoopback(listener)
        listen(listener, 8)
        Thread.detachNewThread { [weak self] in
            while true {
                let client = accept(listener, nil, nil)
                guard client >= 0 else { return }
                self?.lock.withLock { self?.accepted += 1 }
                var yes: Int32 = 1
                setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
                Thread.detachNewThread {
                    handler(client)
                    close(client)
                }
            }
        }
    }

    deinit { close(listener) }

    /// Reads until the blank line that ends an HTTP request, or until nothing arrives for a second.
    static func readRequest(_ client: Int32) -> [UInt8] {
        var received: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 2048)
        while !received.contains([13, 10, 13, 10]) {
            var waiting = pollfd(fd: client, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, 1000) > 0 else { break }
            let count = recv(client, &buffer, buffer.count, 0)
            guard count > 0 else { break }
            received += buffer[0..<count]
        }
        return received
    }

    /// Reads a whole request, its body included, going by the Content-Length it states.
    static func readRequestWithBody(_ client: Int32) -> String {
        var received = readRequest(client)
        func split() -> (head: String, body: Int)? {
            guard let end = received.firstRange(of: [13, 10, 13, 10]) else { return nil }
            return (String(decoding: received[..<end.lowerBound], as: UTF8.self), received.count - end.upperBound)
        }
        guard let head = split()?.head else { return String(decoding: received, as: UTF8.self) }
        let stated = head.split(separator: "\r\n").first { $0.lowercased().hasPrefix("content-length:") }
        let length = stated.flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
        var buffer = [UInt8](repeating: 0, count: 4096)
        while let got = split()?.body, got < length {
            var waiting = pollfd(fd: client, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, 1000) > 0 else { break }
            let count = recv(client, &buffer, buffer.count, 0)
            guard count > 0 else { break }
            received += buffer[0..<count]
        }
        return String(decoding: received, as: UTF8.self)
    }

    /// A whole JSON reply with the given status line.
    static func json(_ status: String, _ body: String, extra: String = "") -> String {
        "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\n\(extra)Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
    }

    @discardableResult static func write(_ client: Int32, _ text: String) -> Bool {
        let bytes = Array(text.utf8)
        return send(client, bytes, bytes.count, 0) == bytes.count
    }
}

/// A port on 127.0.0.1 that is bound but not listening, so connections to it are refused.
final class ClosedPort: @unchecked Sendable {
    let port: Int
    private let descriptor: Int32

    init() {
        descriptor = socket(AF_INET, SOCK_STREAM, 0)
        port = bindLoopback(descriptor)
    }

    deinit { close(descriptor) }
}

/// A UDP responder on 127.0.0.1 that counts what it receives and may answer.
final class TestUDPResponder: @unchecked Sendable {
    let port: Int
    private let descriptor: Int32
    private let lock = NSLock()
    private var datagrams = 0

    var received: Int { lock.withLock { datagrams } }

    init(reply: @escaping @Sendable ([UInt8]) -> [UInt8]?) {
        let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
        self.descriptor = descriptor
        port = bindLoopback(descriptor)
        Thread.detachNewThread { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 2048)
            while true {
                var sender = sockaddr_in()
                var length = socklen_t(MemoryLayout<sockaddr_in>.size)
                let count = withUnsafeMutablePointer(to: &sender) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(descriptor, &buffer, buffer.count, 0, $0, &length) }
                }
                guard count > 0 else { return }
                self?.lock.withLock { self?.datagrams += 1 }
                guard let answer = reply(Array(buffer[0..<count])) else { continue }
                _ = withUnsafePointer(to: &sender) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(descriptor, answer, answer.count, 0, $0, length) }
                }
            }
        }
    }

    deinit { close(descriptor) }
}

extension Array where Element == UInt8 {
    func contains(_ pattern: [UInt8]) -> Bool {
        guard count >= pattern.count else { return false }
        return (0...(count - pattern.count)).contains { Array(self[$0..<($0 + pattern.count)]) == pattern }
    }
}
