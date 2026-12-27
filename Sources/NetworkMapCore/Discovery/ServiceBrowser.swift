import Darwin
import Foundation

public protocol ServiceBrowsing: Sendable {
    /// Services as they are heard, and again whenever more is learned about one. Ends when the consumer stops.
    func records() -> AsyncStream<ServiceRecord>
}

/// Speaks multicast DNS directly: listens on UDP 5353 and asks which services exist.
/// (The system's Bonjour service refuses to list everything; see docs/spikes.)
public struct LiveServiceBrowser: ServiceBrowsing {
    public init() {}

    public func records() -> AsyncStream<ServiceRecord> {
        AsyncStream { continuation in
            let listener = Listener(continuation)
            continuation.onTermination = { _ in listener.stop() }
            Thread.detachNewThread { listener.run() }
        }
    }

    private final class Listener: @unchecked Sendable {
        private static let group = IPv4(value: (224 << 24) | 251)
        private static let port = 5353
        private let continuation: AsyncStream<ServiceRecord>.Continuation
        private let lock = NSLock()
        private var stopped = false

        init(_ continuation: AsyncStream<ServiceRecord>.Continuation) { self.continuation = continuation }

        func stop() { lock.withLock { stopped = true } }

        func run() {
            defer { continuation.finish() }
            let own = Subnet.current()?.own
            guard let descriptor = SocketKit.datagramSocket(sendingFrom: own) else { return }
            defer { close(descriptor) }

            var yes: Int32 = 1
            setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(descriptor, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
            let bound = SocketKit.withSocketAddress(SocketKit.address(IPv4(value: 0), port: Self.port)) { bind(descriptor, $0, $1) }
            var membership = ip_mreq(
                imr_multiaddr: in_addr(s_addr: Self.group.value.bigEndian),
                imr_interface: in_addr(s_addr: (own?.value ?? 0).bigEndian))
            guard bound == 0,
                  setsockopt(descriptor, IPPROTO_IP, IP_ADD_MEMBERSHIP, &membership, socklen_t(MemoryLayout<ip_mreq>.size)) == 0
            else { return }

            func ask(_ name: String, _ type: UInt16) {
                _ = SocketKit.send([UInt8](DNSMessage.query(name, type: type, id: 0)), on: descriptor, to: Self.group, port: Self.port)
                usleep(10_000)
            }

            var assembler = ServiceAssembler()
            var nextRound = ContinuousClock.now
            while !lock.withLock({ stopped }) {
                if ContinuousClock.now >= nextRound {
                    assembler.forgetQuestions()
                    ask("_services._dns-sd._udp.local", DNSMessage.pointer)
                    for type in assembler.typeNames { ask(type + ".local", DNSMessage.pointer) }
                    nextRound = ContinuousClock.now + .seconds(60)
                }
                guard let datagram = SocketKit.receive(on: descriptor, until: ContinuousClock.now + .milliseconds(250)),
                      datagram.bytes.count > 12, datagram.bytes[2] & 0x80 != 0
                else { continue }
                let outcome = assembler.absorb(DNSMessage.records(in: Data(datagram.bytes)), from: datagram.sender)
                for record in outcome.records { continuation.yield(record) }
                for question in outcome.questions.prefix(40) { ask(question.name, question.type) }
            }
        }
    }
}
