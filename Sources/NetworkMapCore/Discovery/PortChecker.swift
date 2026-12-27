import Darwin
import Foundation

public protocol PortChecking: Sendable {
    /// Which of `ports` accept a connection. Tried one at a time, so a device never sees two connections at once.
    func openPorts(on address: IPv4, among ports: [Int], timeout: Duration) async -> [Int]
}

public struct LivePortChecker: PortChecking {
    public init() {}

    public func openPorts(on address: IPv4, among ports: [Int], timeout: Duration) async -> [Int] {
        await SocketKit.offload {
            ports.filter { port in
                guard let descriptor = SocketKit.connect(to: address, port: port, timeout: timeout) else { return false }
                close(descriptor)
                return true
            }
        }
    }
}

public protocol GreetingReading: Sendable {
    /// The line a service sends when a connection opens. Nothing is ever sent to it.
    func greeting(from address: IPv4, port: Int) async -> String?
}

public struct LiveGreetingReader: GreetingReading {
    public init() {}

    public func greeting(from address: IPv4, port: Int) async -> String? {
        await SocketKit.offload {
            guard let descriptor = SocketKit.connect(to: address, port: port, timeout: .seconds(1)) else { return nil }
            defer { close(descriptor) }
            guard SocketKit.wait(descriptor, for: POLLIN, until: ContinuousClock.now + .milliseconds(1500)) else { return nil }
            var buffer = [UInt8](repeating: 0, count: 256)
            let count = recv(descriptor, &buffer, buffer.count, 0)
            guard count > 0 else { return nil }
            let line = buffer[0..<count].prefix { $0 != 10 && $0 != 13 }.filter { (0x20...0x7E).contains($0) }
            let text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : String(text.prefix(120))
        }
    }
}
