import Foundation

/// One record from a DNS or multicast DNS answer.
public struct DNSRecord: Sendable, Equatable {
    public let name: String
    public let type: UInt16
    public let data: DNSData

    public init(name: String, type: UInt16, data: DNSData) {
        self.name = name
        self.type = type
        self.data = data
    }
}

public enum DNSData: Sendable, Equatable {
    case pointer(String)
    case address(IPv4)
    case service(host: String, port: Int)
    case text([String: String])
    case other
}

/// Builds DNS questions and reads DNS answers. One reader serves both multicast DNS (Bonjour)
/// and the name lookup sent to the router. It never trusts a length or an offset in the message.
public enum DNSMessage {
    public static let address: UInt16 = 1
    public static let pointer: UInt16 = 12
    public static let text: UInt16 = 16
    public static let service: UInt16 = 33

    /// A question with identifier 0 is a multicast DNS question; any other identifier asks a
    /// DNS server (the router) to look the name up.
    public static func query(_ name: String, type: UInt16, id: UInt16) -> Data {
        var bytes: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), id == 0 ? 0 : 1, 0, 0, 1, 0, 0, 0, 0, 0, 0]
        for label in name.split(separator: ".") {
            let text = Array(label.utf8.prefix(63))
            bytes.append(UInt8(text.count))
            bytes += text
        }
        bytes += [0, UInt8(type >> 8), UInt8(type & 0xFF), 0, 1]
        return Data(bytes)
    }

    public static func reverseName(for address: IPv4) -> String {
        let value = address.value
        return "\(value & 0xFF).\((value >> 8) & 0xFF).\((value >> 16) & 0xFF).\(value >> 24).in-addr.arpa"
    }

    /// Every record in the answer, authority and additional sections, up to the first one that is cut short or malformed.
    public static func records(in data: Data) -> [DNSRecord] {
        let message = [UInt8](data)
        guard message.count >= 12 else { return [] }
        func word(_ at: Int) -> Int { Int(message[at]) << 8 | Int(message[at + 1]) }

        var offset = 12
        for _ in 0..<word(4) {
            guard let name = readName(message, offset), name.next + 4 <= message.count else { return [] }
            offset = name.next + 4
        }
        var records: [DNSRecord] = []
        for _ in 0..<(word(6) + word(8) + word(10)) {
            guard let name = readName(message, offset), name.next + 10 <= message.count else { break }
            let type = UInt16(word(name.next))
            let length = word(name.next + 8)
            let start = name.next + 10
            guard start + length <= message.count else { break }
            records.append(DNSRecord(name: name.text, type: type, data: decode(type, message, start, length)))
            offset = start + length
        }
        return records
    }

    private static func decode(_ type: UInt16, _ message: [UInt8], _ start: Int, _ length: Int) -> DNSData {
        switch type {
        case address where length == 4:
            let value = message[start..<(start + 4)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            return .address(IPv4(value: value))
        case pointer:
            guard let target = readName(message, start) else { return .other }
            return .pointer(target.text)
        case service where length >= 7:
            guard let host = readName(message, start + 6) else { return .other }
            return .service(host: host.text, port: Int(message[start + 4]) << 8 | Int(message[start + 5]))
        case text:
            return .text(textFields(message[start..<(start + length)]))
        default:
            return .other
        }
    }

    /// A text record is a run of length-prefixed `key=value` strings.
    static func textFields(_ bytes: ArraySlice<UInt8>) -> [String: String] {
        var fields: [String: String] = [:]
        var index = bytes.startIndex
        while index < bytes.endIndex {
            let length = Int(bytes[index])
            let start = index + 1
            guard start + length <= bytes.endIndex else { break }
            index = start + length
            let entry = bytes[start..<index]
            guard !entry.isEmpty else { continue }
            let split = entry.firstIndex(of: UInt8(ascii: "=")) ?? entry.endIndex
            let key = String(decoding: entry[..<split], as: UTF8.self)
            guard !key.isEmpty, fields[key] == nil else { continue }
            let value = split < entry.endIndex ? entry[(split + 1)...] : []
            fields[key] = String(validating: value, as: UTF8.self) ?? value.map { hexDigits($0) }.joined()
        }
        return fields
    }

    private static func hexDigits(_ byte: UInt8) -> String {
        let text = String(byte, radix: 16)
        return text.count == 1 ? "0" + text : text
    }

    /// Reads a possibly compressed name. Returns nil when it runs off the message or loops.
    static func readName(_ message: [UInt8], _ start: Int) -> (text: String, next: Int)? {
        var labels: [String] = []
        var offset = start
        var next: Int?
        var jumps = 0
        while true {
            guard offset >= 0, offset < message.count else { return nil }
            let length = Int(message[offset])
            if length == 0 {
                offset += 1
                break
            }
            if length & 0xC0 == 0xC0 {
                guard offset + 1 < message.count, jumps < 32 else { return nil }
                if next == nil { next = offset + 2 }
                offset = (length & 0x3F) << 8 | Int(message[offset + 1])
                jumps += 1
                continue
            }
            guard length < 64, offset + 1 + length <= message.count else { return nil }
            labels.append(String(decoding: message[(offset + 1)..<(offset + 1 + length)], as: UTF8.self))
            offset += 1 + length
        }
        return (labels.joined(separator: "."), next ?? offset)
    }
}
