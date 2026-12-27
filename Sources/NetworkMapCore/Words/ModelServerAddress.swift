import Foundation

/// Where a model server is. Only this Mac or this network is accepted: a device's facts never go further.
public struct ModelServerAddress: Sendable, Equatable {
    /// The server's address without a path, such as `http://localhost:11434`.
    public let base: URL

    /// Reads what the user typed: `localhost:11434`, `http://192.168.1.20:1234/v1`, `studio.local:11434`.
    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host?.lowercased(), Self.isNearby(host),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { return nil }
        if let port = parts.port, !(1...65535).contains(port) { return nil }
        var path = parts.path
        while path.hasSuffix("/") { path.removeLast() }
        guard path.isEmpty || path.lowercased() == "/v1" else { return nil }

        var tidy = URLComponents()
        tidy.scheme = scheme
        tidy.host = host
        tidy.port = parts.port
        guard let base = tidy.url else { return nil }
        self.base = base
    }

    /// True when the server is on this Mac itself, where no network is involved.
    public var isOnThisMac: Bool {
        guard let host = base.host?.lowercased() else { return false }
        return host == "localhost" || IPv4(host).map { $0.value >> 24 == 127 } == true
    }

    /// Whether a device's facts would stay on the network this Mac is on. A private address somewhere
    /// else (through a VPN, or a router upstream) is not on it. A `.local` name cannot be placed by
    /// address; the network it was chosen on vouches for it.
    public func isWithin(_ subnet: Subnet?) -> Bool {
        if isOnThisMac { return true }
        guard let subnet else { return false }
        guard let host = base.host, let address = IPv4(host) else { return true }
        return subnet.contains(address)
    }

    /// This Mac, a private address, or a name only this network answers for (`something.local`).
    static func isNearby(_ host: String) -> Bool {
        if host == "localhost" { return true }
        if let address = IPv4(host) { return address.isPrivate }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count == 2 && labels[1] == "local" && !labels[0].isEmpty
            && labels[0].allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
}
