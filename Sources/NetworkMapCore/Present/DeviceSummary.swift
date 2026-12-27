import Foundation

/// Everything the detail pane says about one device: plain words first, the technical layer behind them.
public struct DeviceSummary: Sendable, Equatable {
    public struct Line: Sendable, Equatable, Identifiable {
        public let label: String
        public let value: String
        public var id: String { label + "\u{1F}" + value }
    }

    public let headline: String
    /// The line under the name: maker and model, without repeating the name.
    public let subtitle: String
    public let status: String
    /// Said when all that is known of the maker is who made the radio inside.
    public let radioNote: String?
    public let facts: [Line]
    /// The evidence that decided what kind of device it is, as sentences.
    public let because: [String]
    /// Every fact the device revealed, verbatim.
    public let said: [Line]
    public let offers: [String]

    public init(_ device: Device, at now: Date) {
        let verdict = KindRules.kind(from: device.evidence)
        let kind = device.effectiveKind
        let isGuess = device.userKind == nil && device.kindIsGuess

        var headline: String
        switch (kind != .unknown, device.maker) {
        case (true, let maker?):
            let what = kind.called(by: maker)
            // With nothing announced, the kind can only have come from who made it.
            let clue = verdict == nil ? "who made it" : Self.clue(verdict?.because.first)
            headline = isGuess
                ? "Probably \(Self.article(what)) \(what), going by \(clue)."
                : "\(Self.article(what).capitalized) \(what)."
        case (true, nil):
            let a = Self.article(kind.noun)
            headline = isGuess ? "Probably \(a) \(kind.noun), going by \(Self.clue(verdict?.because.first))." : "\(a.capitalized) \(kind.noun)."
        case (false, let maker?):
            headline = "\(Self.article(maker).capitalized) \(maker) device that doesn't say what it is."
        case (false, nil):
            headline = "A device that says nothing about itself."
        }
        // Its name is worth saying unless it is only what it is: a Home Assistant server called "Home Assistant".
        let plain = [device.maker, kind == .unknown ? nil : kind.called(by: device.maker)].compactMap { $0?.lowercased() }
        if let name = device.deviceName, !name.isEmpty, !plain.contains(name.lowercased()) { headline += " It goes by “\(name)”." }
        self.headline = headline
        radioNote = device.maker == nil
            ? device.partMaker.map {
                "Its Wi-Fi chip is from \($0), which makes radios for other brands' products, so the name on the box is someone else's."
            }
            : nil

        let shown = device.displayName.lowercased()
        let under = [device.maker, device.model].compactMap { $0 }.filter { !$0.isEmpty && $0.lowercased() != shown }
        if !under.isEmpty {
            subtitle = under.joined(separator: " · ")
        } else if kind != .unknown, kind.noun.lowercased() != shown {
            subtitle = kind.noun.prefix(1).uppercased() + kind.noun.dropFirst()
        } else {
            subtitle = "Maker unknown"
        }

        if let reply = device.lastReplyMs {
            status = "Answering in " + (reply < 1 ? "under 1 ms" : "\(Int(reply.rounded())) ms")
        } else {
            status = "Not answering. Last seen \(Self.ago(now.timeIntervalSince(device.lastSeen)))."
        }

        var facts: [Line] = []
        if !device.addresses.isEmpty {
            facts.append(Line(label: "Address", value: device.addresses.sorted().map(\.description).joined(separator: ", ")))
        }
        if let maker = device.maker {
            facts.append(Line(label: "Maker", value: maker + (device.userMaker != nil ? " (your choice)" : "")))
        }
        if let part = device.partMaker { facts.append(Line(label: "Wi-Fi chip by", value: part)) }
        if let model = device.model { facts.append(Line(label: "Model", value: model)) }
        if kind != .unknown {
            let note = device.userKind != nil ? " (your choice)" : isGuess ? " (a guess)" : ""
            facts.append(Line(label: "Kind", value: kind.noun.prefix(1).uppercased() + kind.noun.dropFirst() + note))
        }
        if !device.openPorts.isEmpty {
            facts.append(Line(label: "Open ports", value: device.openPorts.map(String.init).joined(separator: ", ")))
        }
        facts.append(Line(label: "Hardware address", value: device.hardwareAddress?.description ?? "Hidden from apps by macOS"))
        self.facts = facts

        var because = (verdict?.because ?? []).map(Self.sentence)
        if device.userMaker != nil { because.insert("You said who made it.", at: 0) }
        if device.userKind != nil { because.insert("You said what it is.", at: 0) }
        self.because = because

        said = device.evidence.map { Line(label: "\($0.source.rawValue)/\($0.key)", value: $0.value) }
        offers = Self.offers(of: device)
    }

    private static func article(_ word: String) -> String {
        // "HP" and "Xbox" start with a vowel sound though not a vowel.
        word.hasPrefix("HP ") || word == "HP" || word.hasPrefix("Xbox") || "aeiou".contains(word.lowercased().prefix(1)) ? "an" : "a"
    }

    private static func clue(_ evidence: Evidence?) -> String {
        switch evidence?.source {
        case .routerName: "its name"
        case .bonjour where evidence?.key == "name" || evidence?.key == "host" || evidence?.key == "text.fn": "its name"
        case .upnp where evidence?.key == "friendlyName": "its name"
        case .port: "an open port"
        case .upnp: "how it describes itself"
        default: "what it announces"
        }
    }

    private static func sentence(_ evidence: Evidence) -> String {
        switch (evidence.source, evidence.key) {
        case (.bonjour, "type"): "It advertises the Bonjour service \(evidence.value)."
        case (.bonjour, "name"), (.bonjour, "host"), (.bonjour, "text.fn"), (.upnp, "friendlyName"):
            "It announces itself as “\(evidence.value)”."
        case (.bonjour, let key) where key.hasPrefix("text."): "It states \(key.dropFirst(5)) = \(evidence.value)."
        case (.upnp, "deviceType"):
            "Its UPnP description gives the type \(evidence.value.split(separator: ":").dropLast().last.map(String.init) ?? evidence.value)."
        case (.upnp, let key): "Its UPnP description gives \(key) = \(evidence.value)."
        case (.routerName, _): "The router knows it as “\(evidence.value)”."
        case (.port, _): "Port \(evidence.value) is open."
        default: "\(evidence.source.rawValue) \(evidence.key) = \(evidence.value)"
        }
    }

    private static func ago(_ seconds: TimeInterval) -> String {
        func count(_ value: Int, _ unit: String) -> String { "\(value) \(unit)\(value == 1 ? "" : "s") ago" }
        switch seconds {
        case ..<90: return "just now"
        case ..<5400: return count(Int((seconds / 60).rounded()), "minute")
        case ..<129_600: return count(Int((seconds / 3600).rounded()), "hour")
        default: return count(Int((seconds / 86_400).rounded()), "day")
        }
    }

    private static let services: [(type: String, offer: String)] = [
        ("_airplay._tcp", "AirPlay: play video or sound to it"), ("_raop._tcp", "AirPlay: play video or sound to it"),
        ("_googlecast._tcp", "Google Cast: send video or sound to it"), ("_hap._tcp", "HomeKit: control it from the Home app"),
        ("_homeconnect._tcp", "Home Connect: control it from its own app"), ("_spotify-connect._tcp", "Spotify Connect"),
        ("_home-assistant._tcp", "Home Assistant: its dashboard, with an account on it"),
        ("_hue._tcp", "Philips Hue: control its lights from the Hue app"), ("_adisk._tcp", "Time Machine: a disk that Macs can back up to"),
        ("_sonos._tcp", "Sonos: play music from the Sonos app"), ("_ipp._tcp", "Printing"), ("_ipps._tcp", "Printing"),
        ("_printer._tcp", "Printing"), ("_ssh._tcp", "Remote login (SSH), with an account on it"),
        ("_smb._tcp", "File sharing, with an account on it"), ("_afpovertcp._tcp", "File sharing, with an account on it"),
    ]

    static func offers(of device: Device) -> [String] {
        var offers: [String] = []
        func add(_ offer: String) { if !offers.contains(offer) { offers.append(offer) } }
        let types = Set(device.evidence.filter { $0.source == .bonjour && $0.key == "type" }.map { $0.value.lowercased() })
        for service in services where types.contains(service.type) { add(service.offer) }
        if device.openPorts.contains(22) { add("Remote login (SSH), with an account on it") }
        if device.openPorts.contains(445) { add("File sharing, with an account on it") }
        if let address = device.addresses.min() {
            if device.openPorts.contains(443) {
                add("A web page at https://\(address)")
            } else if device.openPorts.contains(80) {
                add("A web page at http://\(address)")
            } else if let port = device.openPorts.first(where: { [8080, 8008, 8888, 8443].contains($0) }) {
                add("A web page at \(port == 8443 ? "https" : "http")://\(address):\(port)")
            }
        }
        if device.openPorts.contains(554) || device.openPorts.contains(8554) { add("A video stream, with its own app or password") }
        return offers
    }
}
