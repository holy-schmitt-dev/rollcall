import Foundation

/// A device's answer to a UPnP search.
public struct SSDPReply: Sendable, Equatable {
    public let location: URL?
    public let server: String?
    public let searchTarget: String?
    public let usn: String?

    public init(location: URL?, server: String?, searchTarget: String?, usn: String?) {
        self.location = location
        self.server = server
        self.searchTarget = searchTarget
        self.usn = usn
    }

    public static func parse(_ data: Data) -> SSDPReply? {
        let lines = String(decoding: data.prefix(8192), as: UTF8.self).split(whereSeparator: \.isNewline)
        guard let first = lines.first, first.hasPrefix("HTTP/") || first.hasPrefix("NOTIFY ") else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            if headers[name] == nil { headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) }
        }
        return SSDPReply(
            location: headers["location"].flatMap { URL(string: $0) },
            server: headers["server"], searchTarget: headers["st"] ?? headers["nt"], usn: headers["usn"])
    }
}
