/// A device's hardware (MAC) address, held in one normal form: `d0:3f:27:01:0a:ff`.
public struct HardwareAddress: Hashable, Sendable, Codable, CustomStringConvertible {
    public let description: String

    /// Accepts colons or dashes, capitals, and octets written without a leading zero.
    public init?(_ text: String) {
        let parts = text.split(omittingEmptySubsequences: false) { $0 == ":" || $0 == "-" }
        guard parts.count == 6 else { return nil }
        var octets: [String] = []
        for part in parts {
            guard (1...2).contains(part.count), part.allSatisfy(\.isHexDigit) else { return nil }
            octets.append((part.count == 1 ? "0" : "") + part.lowercased())
        }
        description = octets.joined(separator: ":")
    }

    /// The first three octets, which the maker registry is keyed by.
    public var prefix: String { String(description.prefix(8)) }

    /// True for addresses a device made up for itself (phones and laptops do this for privacy).
    public var isPrivate: Bool {
        guard let first = UInt8(description.prefix(2), radix: 16) else { return false }
        return first & 0x02 != 0
    }

    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let address = HardwareAddress(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a hardware address"))
        }
        self = address
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
