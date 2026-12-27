/// Where a fact about a device came from.
public enum EvidenceSource: String, Codable, Sendable {
    case neighbour, ping, bonjour, upnp, port, web, greeting, router, routerName, user
}

/// One thing a device revealed, kept verbatim so the detail pane can show how the app knows.
public struct Evidence: Hashable, Sendable, Codable {
    public let source: EvidenceSource
    public let key: String
    public let value: String
    /// Which announcement said it (a Bonjour service type, a UPnP description), so that what the same
    /// announcement says later can take its place. Two facts are the same fact whoever said them.
    public let origin: String?

    public init(source: EvidenceSource, key: String, value: String, origin: String? = nil) {
        self.source = source
        self.key = key
        self.value = value
        self.origin = origin
    }

    public static func == (left: Evidence, right: Evidence) -> Bool {
        left.source == right.source && left.key == right.key && left.value == right.value
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(source)
        hasher.combine(key)
        hasher.combine(value)
    }

    /// True when this fact is a software or firmware version.
    public var isSoftwareVersion: Bool {
        let name = key.split(separator: ".").last.map { $0.lowercased() } ?? ""
        return Self.versionKeys.contains(name) && !value.isEmpty
    }

    private static let versionKeys: Set<String> = [
        "osvers", "srcvers", "vers", "version", "fv", "firmwareversion", "softwareversion", "swversion",
        "fwversion", "server",
    ]
}
