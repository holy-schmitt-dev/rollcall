import Foundation

/// A port a device has asked the router to open to the internet.
public struct PortMapping: Sendable, Equatable {
    public let externalPort: Int
    public let internalPort: Int
    public let internalClient: IPv4?
    public let proto: String
    public let description: String

    public init(externalPort: Int, internalPort: Int, internalClient: IPv4?, proto: String, description: String) {
        self.externalPort = externalPort
        self.internalPort = internalPort
        self.internalClient = internalClient
        self.proto = proto
        self.description = description
    }
}

/// Reads the router's answers to the two read-only questions the app asks it.
public enum RouterReplies {
    /// Works for a single entry and for a whole list (which routers send as escaped XML). A fault means no mappings.
    public static func portMappings(_ data: Data) -> [PortMapping] {
        let chunks = readable(data).components(separatedBy: "NewExternalPort>")
        // Opening and closing tags both end a chunk: odd chunks start with a port, the next one holds the rest of that entry.
        return stride(from: 1, to: chunks.count, by: 2).compactMap { index in
            guard let external = Int(chunks[index].prefix(while: \.isNumber)) else { return nil }
            let rest = index + 1 < chunks.count ? chunks[index + 1] : ""
            return PortMapping(
                externalPort: external,
                internalPort: field("NewInternalPort", in: rest).flatMap { Int($0) } ?? external,
                internalClient: field("NewInternalClient", in: rest).flatMap { IPv4($0) },
                proto: field("NewProtocol", in: rest) ?? "",
                description: field("NewPortMappingDescription", in: rest) ?? field("NewDescription", in: rest) ?? "")
        }
    }

    /// Nil when the reply does not say.
    public static func isConnected(_ data: Data) -> Bool? {
        field("NewConnectionStatus", in: readable(data)).map { $0 == "Connected" }
    }

    private static func readable(_ data: Data) -> String {
        String(decoding: data.prefix(Bounds.bytes), as: UTF8.self)
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func field(_ name: String, in text: String) -> String? {
        guard let open = text.range(of: name + ">") else { return nil }
        let rest = text[open.upperBound...]
        return String(rest[..<(rest.firstIndex(of: "<") ?? rest.endIndex)])
    }
}
