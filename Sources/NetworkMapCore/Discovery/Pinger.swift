import Darwin
import Foundation

public protocol Pinging: Sendable {
    /// How long one echo took to come back, or nil when none came within the timeout.
    func ping(_ address: IPv4, timeout: Duration) async -> Duration?
}

/// Sends one ICMP echo through a datagram socket, which needs no admin rights.
public struct LivePinger: Pinging {
    public init() {}

    public func ping(_ address: IPv4, timeout: Duration) async -> Duration? {
        await SocketKit.offload {
            let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
            guard descriptor >= 0 else { return nil }
            defer { close(descriptor) }
            let sequence = UInt16.random(in: 0...UInt16.max)
            let packet = Self.echoRequest(identifier: UInt16(truncatingIfNeeded: getpid()), sequence: sequence)
            let started = ContinuousClock.now
            guard SocketKit.send(packet, on: descriptor, to: address, port: 0) > 0 else { return nil }
            while let datagram = SocketKit.receive(on: descriptor, until: started + timeout) {
                let bytes = datagram.bytes
                // macOS hands back the IP header in front of the ICMP message.
                let start = bytes[0] >> 4 == 4 ? Int(bytes[0] & 0x0F) * 4 : 0
                guard datagram.sender == address, bytes.count >= start + 8, bytes[start] == 0,
                      bytes[start + 6] == UInt8(sequence >> 8), bytes[start + 7] == UInt8(sequence & 0xFF)
                else { continue }
                return ContinuousClock.now - started
            }
            return nil
        }
    }

    static func echoRequest(identifier: UInt16, sequence: UInt16) -> [UInt8] {
        var packet: [UInt8] = [
            8, 0, 0, 0,
            UInt8(identifier >> 8), UInt8(identifier & 0xFF), UInt8(sequence >> 8), UInt8(sequence & 0xFF),
        ]
        packet += Array("netmap!!".utf8)
        var sum: UInt32 = 0
        for index in stride(from: 0, to: packet.count, by: 2) {
            sum += (UInt32(packet[index]) << 8) | UInt32(packet[index + 1])
        }
        while sum >> 16 != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        let checksum = ~UInt16(truncatingIfNeeded: sum)
        packet[2] = UInt8(checksum >> 8)
        packet[3] = UInt8(checksum & 0xFF)
        return packet
    }
}
