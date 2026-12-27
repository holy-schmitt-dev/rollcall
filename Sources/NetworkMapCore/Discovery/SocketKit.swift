import Darwin
import Foundation

/// Small, careful wrappers over BSD sockets. Every wait has a deadline.
enum SocketKit {
    /// Runs blocking socket work off the cooperative thread pool.
    static func offload<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: work()) }
        }
    }

    static func address(_ ip: IPv4, port: Int) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(clamping: port).bigEndian
        address.sin_addr.s_addr = ip.value.bigEndian
        return address
    }

    static func withSocketAddress<Result>(_ address: sockaddr_in, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Result) -> Result {
        var address = address
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }

    /// Sends one datagram. Returns the byte count, or -1 with `errno` set.
    static func send(_ bytes: [UInt8], on descriptor: Int32, to ip: IPv4, port: Int) -> Int {
        withSocketAddress(address(ip, port: port)) { pointer, length in
            bytes.withUnsafeBytes { sendto(descriptor, $0.baseAddress, $0.count, 0, pointer, length) }
        }
    }

    static func milliseconds(until deadline: ContinuousClock.Instant) -> Int32 {
        let (seconds, attoseconds) = (deadline - ContinuousClock.now).components
        return Int32(clamping: max(0, seconds * 1000 + attoseconds / 1_000_000_000_000_000))
    }

    static func wait(_ descriptor: Int32, for events: Int32, until deadline: ContinuousClock.Instant) -> Bool {
        while true {
            var waiting = pollfd(fd: descriptor, events: Int16(events), revents: 0)
            let result = poll(&waiting, 1, milliseconds(until: deadline))
            if result > 0 { return true }
            if result == 0 || errno != EINTR { return false }
        }
    }

    /// One datagram and who sent it, or nil when the deadline passes first.
    static func receive(on descriptor: Int32, until deadline: ContinuousClock.Instant) -> (bytes: [UInt8], sender: IPv4)? {
        guard wait(descriptor, for: POLLIN, until: deadline) else { return nil }
        var buffer = [UInt8](repeating: 0, count: 9000)
        var sender = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = buffer.withUnsafeMutableBytes { bytes in
            withUnsafeMutablePointer(to: &sender) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(descriptor, bytes.baseAddress, bytes.count, 0, $0, &length)
                }
            }
        }
        guard count > 0 else {
            usleep(50_000)  // a broken socket must not turn a caller's loop into a spin
            return nil
        }
        return (Array(buffer[0..<count]), IPv4(value: UInt32(bigEndian: sender.sin_addr.s_addr)))
    }

    /// Opens a TCP connection, giving up at the timeout. The caller closes the descriptor.
    static func connect(to ip: IPv4, port: Int, timeout: Duration) -> Int32? {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        let started = withSocketAddress(address(ip, port: port)) { Darwin.connect(descriptor, $0, $1) }
        if started != 0 {
            var failure: Int32 = 0
            var size = socklen_t(MemoryLayout<Int32>.size)
            guard errno == EINPROGRESS, wait(descriptor, for: POLLOUT, until: ContinuousClock.now + timeout),
                  getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &failure, &size) == 0, failure == 0
            else {
                close(descriptor)
                return nil
            }
        }
        return descriptor
    }

    /// A UDP socket that sends multicast out of the interface holding `own`.
    static func datagramSocket(sendingFrom own: IPv4?) -> Int32? {
        let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else { return nil }
        if let own {
            var outgoing = in_addr(s_addr: own.value.bigEndian)
            setsockopt(descriptor, IPPROTO_IP, IP_MULTICAST_IF, &outgoing, socklen_t(MemoryLayout<in_addr>.size))
        }
        return descriptor
    }
}

/// Runs one of the system's own read-only tools and returns what it printed.
enum ToolRunner {
    static func run(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
