import Darwin
import Foundation

/// Where this Mac sits on the network it is connected to.
public struct Subnet: Sendable, Equatable {
    public struct Interface: Sendable, Equatable {
        public let name: String
        public let address: IPv4
        public let prefixLength: Int

        public init(name: String, address: IPv4, prefixLength: Int) {
            self.name = name
            self.address = address
            self.prefixLength = prefixLength
        }
    }

    public let own: IPv4
    /// This Mac's other addresses on the same network: a Mac on Wi-Fi and a wired dock is there twice.
    public let others: [IPv4]
    public let router: IPv4?
    public let prefixLength: Int

    public init(own: IPv4, router: IPv4?, prefixLength: Int, others: [IPv4] = []) {
        self.own = own
        self.others = others
        self.router = router
        self.prefixLength = prefixLength
    }

    /// The addresses a sweep may ping: this Mac's subnet, or only the 254 around it when the subnet is bigger.
    public func sweepAddresses() -> [IPv4] {
        let bits = min(max(prefixLength, 24), 32)
        guard bits <= 30 else { return [] }
        let size = UInt32(1) << UInt32(32 - bits)
        let network = own.value & ~(size - 1)
        return (1..<(size - 1)).map { IPv4(value: network + $0) }.filter { $0 != own }
    }

    /// True for an address on this Mac's own network. Nothing is ever sent to an address that is not.
    public func contains(_ address: IPv4) -> Bool {
        guard (8...32).contains(prefixLength) else { return false }
        let mask: UInt32 = prefixLength == 32 ? .max : ~((UInt32(1) << UInt32(32 - prefixLength)) - 1)
        return address.value & mask == own.value & mask
    }

    /// Picks the interface the default route uses, else the first one with a local address.
    public static func choose(interfaces: [Interface], routeInterface: String?, router: IPv4?) -> Subnet? {
        let usable = interfaces.filter { $0.address.isPrivate && $0.address.value >> 24 != 127 }
        guard let chosen = usable.first(where: { $0.name == routeInterface }) ?? usable.first else { return nil }
        let alone = Subnet(own: chosen.address, router: chosen.name == routeInterface ? router : nil, prefixLength: chosen.prefixLength)
        let others = usable.map(\.address).filter { $0 != chosen.address && alone.contains($0) }.sorted()
        return Subnet(own: alone.own, router: alone.router, prefixLength: alone.prefixLength, others: others)
    }

    /// Reads the Mac's interfaces and default route. Nil when it is not on a local network.
    public static func current() -> Subnet? {
        var routeInterface: String?
        var router: IPv4?
        for line in (ToolRunner.run("/sbin/route", ["-n", "get", "default"]) ?? "").split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            if parts[0] == "interface" { routeInterface = parts[1] }
            if parts[0] == "gateway" { router = IPv4(parts[1]) }
        }
        return choose(interfaces: liveInterfaces(), routeInterface: routeInterface, router: router)
    }

    private static func liveInterfaces() -> [Interface] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var found: [Interface] = []
        var cursor = head
        while let entry = cursor {
            cursor = entry.pointee.ifa_next
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0, flags & IFF_POINTOPOINT == 0,
                  let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  let netmask = entry.pointee.ifa_netmask
            else { continue }
            func value(_ pointer: UnsafeMutablePointer<sockaddr>) -> UInt32 {
                pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            }
            found.append(Interface(
                name: String(cString: entry.pointee.ifa_name), address: IPv4(value: value(address)),
                prefixLength: value(netmask).nonzeroBitCount))
        }
        return found
    }
}
