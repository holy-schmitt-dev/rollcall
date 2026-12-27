import Foundation

/// What a device's web front page reveals without logging in: its status, server software and title.
public struct WebHead: Sendable, Equatable {
    public let status: Int
    public let server: String?
    public let title: String?
    public let redirect: String?

    public init(status: Int, server: String?, title: String?, redirect: String?) {
        self.status = status
        self.server = server
        self.title = title
        self.redirect = redirect
    }

    /// From a response already split into parts. Header names must be lowercased. Only the first 64 KB of the body is looked at.
    public static func make(status: Int, headers: [String: String], body: Data) -> WebHead {
        WebHead(status: status, server: headers["server"], title: title(in: body.prefix(Bounds.bytes)), redirect: headers["location"])
    }

    /// From raw response bytes. Nil when they are not an HTTP response.
    public static func parse(_ data: Data) -> WebHead? {
        let bytes = [UInt8](data.prefix(Bounds.bytes))
        let blank = firstRange(of: [13, 10, 13, 10], in: bytes) ?? firstRange(of: [10, 10], in: bytes)
        let head = String(decoding: bytes[..<(blank?.lowerBound ?? bytes.count)], as: UTF8.self)
        let lines = head.split(whereSeparator: \.isNewline)
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ")
        guard parts.count >= 2, parts[0].hasPrefix("HTTP/"), let status = Int(parts[1]) else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            if headers[name] == nil { headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) }
        }
        return make(status: status, headers: headers, body: Data(bytes[(blank?.upperBound ?? bytes.count)...]))
    }

    private static func title(in body: Data) -> String? {
        let page = String(decoding: body, as: UTF8.self)
        guard let open = page.range(of: "<title", options: .caseInsensitive),
              let tagEnd = page[open.upperBound...].firstIndex(of: ">")
        else { return nil }
        let rest = page[page.index(after: tagEnd)...]
        let end = rest.range(of: "</title", options: .caseInsensitive)?.lowerBound ?? rest.endIndex
        let words = rest[..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? nil : String(words.prefix(120))
    }

    private static func firstRange(of pattern: [UInt8], in bytes: [UInt8]) -> Range<Int>? {
        guard bytes.count >= pattern.count else { return nil }
        for start in 0...(bytes.count - pattern.count) where bytes[start] == pattern[0] {
            if Array(bytes[start..<(start + pattern.count)]) == pattern { return start..<(start + pattern.count) }
        }
        return nil
    }
}
