import Foundation

/// One line of the Mac's table of neighbours it has talked to.
public struct NeighbourEntry: Sendable, Equatable {
    public let address: IPv4
    public let hardwareAddress: HardwareAddress?

    public init(address: IPv4, hardwareAddress: HardwareAddress?) {
        self.address = address
        self.hardwareAddress = hardwareAddress
    }
}

public enum NeighbourTable {
    /// Reads the text `arp -an` prints. Broadcast and multicast entries are not devices and are skipped.
    public static func parse(_ text: String) -> [NeighbourEntry] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let open = line.firstIndex(of: "("), let close = line[open...].firstIndex(of: ")"),
                  let address = IPv4(String(line[line.index(after: open)..<close])),
                  let at = line.range(of: " at ")
            else { return nil }
            guard !(224...239).contains(address.value >> 24), address.value != UInt32.max else { return nil }
            let hardware = line[at.upperBound...].split(separator: " ").first.flatMap { HardwareAddress(String($0)) }
            if hardware?.description == "ff:ff:ff:ff:ff:ff" { return nil }
            return NeighbourEntry(address: address, hardwareAddress: hardware)
        }
    }
}
