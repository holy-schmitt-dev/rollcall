import Foundation

/// One thing that stands out on the network, in plain words.
public struct Note: Sendable, Equatable, Identifiable {
    public enum Topic: String, Sendable {
        case routerPorts, thisMac, webPages, arrivals, back, notAnswering, slow, silent
    }

    public struct Extra: Sendable, Equatable {
        public let label: String
        public let tag: String
    }

    public let topic: Topic
    public let title: String
    public let detail: String
    /// The devices it is about, so they can be picked from the note.
    public let devices: [String]
    /// At a glance: how many, and of what. Read together they say it: "4", "new since last time".
    public let count: Int
    public let caption: String
    /// What it means, in one short line that names no device: said when the note is opened, above its devices.
    public let hint: String
    /// A short fact to show under one of the note's devices: how long it took to answer, which ports lead to it.
    public let tags: [String: String]
    /// What the note is about that is not a device on the desk, such as an address a port leads to that
    /// the app knows nothing else about. It is shown as a stranger: an unknown machine with a name and a fact.
    public let extras: [Extra]
    /// Good news, with nothing to do about it.
    public let allClear: Bool
    public var id: String { topic.rawValue }

    init(
        topic: Topic, title: String, detail: String, devices: [String], count: Int? = nil, caption: String, hint: String,
        tags: [String: String] = [:], extras: [Extra] = [], allClear: Bool = false
    ) {
        self.topic = topic
        self.title = title
        self.detail = detail
        self.devices = devices
        self.count = count ?? devices.count
        self.caption = caption
        self.hint = hint
        self.tags = tags
        self.extras = extras
        self.allClear = allClear
    }
}

/// "Worth a look": rules decide what deserves a note. Nothing here asks a device anything; it reads
/// what the app already knows.
public enum Notes {
    /// `thisMac` is every address this Mac has on the network, `new` the devices that turned up since the
    /// network was last looked over, `lookedClosely` whether a close look has finished a pass (only
    /// then does a device's silence mean anything), and `back` the devices that returned from a long
    /// absence, with how long each was gone.
    public static func notes(
        for devices: [Device], router: RouterReport?, thisMac: Set<IPv4>, new: Set<String>, lookedClosely: Bool,
        back: [String: TimeInterval] = [:]
    ) -> [Note] {
        var notes: [Note] = []
        if let router, !router.mappings.isEmpty { notes.append(openPorts(router.mappings, devices)) }
        if let note = sharing(devices, thisMac) { notes.append(note) }
        if let note = webPages(devices) { notes.append(note) }
        if let note = arrivals(devices, new) { notes.append(note) }
        if let note = returned(devices, back) { notes.append(note) }
        if lookedClosely, let note = notAnswering(devices, thisMac) { notes.append(note) }
        if let note = slow(devices) { notes.append(note) }
        if let note = silent(devices) { notes.append(note) }
        if let router, router.mappings.isEmpty {
            notes.append(Note(
                topic: .routerPorts, title: "No ports are open to the internet",
                detail: "The router answers that question without a login, and it reports none. "
                    + "Forwards set by hand in the router's own page may not show here.",
                devices: [], caption: "No ports open to the internet", hint: "The router reports none.", allClear: true))
        }
        return notes
    }

    /// What reading the hidden hardware addresses came to. `gained` is how many devices got a maker,
    /// or nil when nothing was read.
    public static func makersSentence(gained: Int?) -> String {
        switch gained {
        case nil: "Nothing was read. The password prompt was cancelled, or macOS gave nothing back."
        case 0?: "The addresses were read, and they named no maker the app did not already have."
        case 1?: "Found who made 1 device."
        case let count?: "Found who made \(count) devices."
        }
    }

    /// What to call each of a note's devices where they are listed side by side, so that they can be told
    /// apart: a name no other shares stands alone, a shared one carries the end of its address, and a
    /// device the app cannot call anything (no name, no known kind) goes by its address. Devices that
    /// have left are skipped.
    public static func labels(for ids: [String], in devices: [Device]) -> [(id: String, label: String)] {
        let found = ids.compactMap { id in devices.first { $0.id == id } }
        var shared: [String: Int] = [:]
        for device in devices { shared[device.displayName, default: 0] += 1 }
        return found.map { device in
            let address = device.addresses.min { $0.value < $1.value }
            // With no name of its own, one that is known for what it is goes by that ("Samsung television").
            guard device.userName != nil || device.deviceName != nil || device.effectiveKind != .unknown else {
                return (device.id, address.map(String.init(describing:)) ?? device.displayName)
            }
            guard shared[device.displayName, default: 0] > 1, let address else { return (device.id, device.displayName) }
            return (device.id, "\(device.displayName) · .\(address.value & 0xFF)")
        }
    }

    // MARK: Rules

    private static func openPorts(_ mappings: [PortMapping], _ devices: [Device]) -> Note {
        var about: [String] = []
        var ports: [String: [String]] = [:]
        var loose: [(address: String, ports: [String])] = []
        let lines = mappings.map { mapping -> String in
            let owner = mapping.internalClient.flatMap { address in devices.first { $0.addresses.contains(address) } }
            if let owner, !about.contains(owner.id) { about.append(owner.id) }
            let target = owner?.displayName ?? mapping.internalClient.map(String.init(describing:)) ?? "a device"
            if let owner {
                ports[owner.id, default: []].append("\(mapping.externalPort)")
            } else {
                let address = mapping.internalClient.map(String.init(describing:)) ?? "A device"
                if let index = loose.firstIndex(where: { $0.address == address }) {
                    loose[index].ports.append("\(mapping.externalPort)")
                } else {
                    loose.append((address, ["\(mapping.externalPort)"]))
                }
            }
            return "\(mapping.externalPort) (\(mapping.proto.uppercased())) to \(target)"
        }
        let count = mappings.count
        return Note(
            topic: .routerPorts, title: count == 1 ? "1 port is open to the internet" : "\(count) ports are open to the internet",
            detail: "The router says it lets these in from outside: \(listed(lines, most: 4)). "
                + "A device usually asks for this itself, for remote access, a game or a media server.",
            devices: about, count: count, caption: count == 1 ? "port open to the internet" : "ports open to the internet",
            hint: count == 1 ? "The router lets this in from outside." : "The router lets these in from outside.",
            tags: ports.mapValues { $0.joined(separator: ", ") },
            extras: loose.map { Note.Extra(label: $0.address, tag: $0.ports.joined(separator: ", ")) })
    }

    /// The sharing services a Mac announces, by what System Settings calls them.
    private static let shared: [(name: String, types: [String])] = [
        ("File Sharing", ["_smb._tcp", "_afpovertcp._tcp"]), ("Remote Login", ["_ssh._tcp", "_sftp-ssh._tcp"]),
        ("Screen Sharing", ["_rfb._tcp"]), ("Remote Management", ["_net-assistant._udp"]),
    ]

    private static func sharing(_ devices: [Device], _ thisMac: Set<IPv4>) -> Note? {
        guard let mac = devices.first(where: { !thisMac.isDisjoint(with: $0.addresses) }) else { return nil }
        let announced = mac.evidence.filter { $0.source == .bonjour && $0.key == "type" }.map(\.value)
        let offered = shared.filter { service in announced.contains { type in service.types.contains(where: type.hasPrefix) } }.map(\.name)
        guard !offered.isEmpty else { return nil }
        return Note(
            topic: .thisMac, title: "This Mac is offering \(joined(offered)) to the network",
            detail: "Every device here can see that. If you don't use \(offered.count == 1 ? "it" : "them"), "
                + "turn \(offered.count == 1 ? "it" : "them") off in System Settings → General → Sharing.",
            devices: [mac.id], count: offered.count, caption: "shared from this Mac",
            hint: offered.count == 1 ? "Anything on this network can reach it." : "Anything on this network can reach these.",
            tags: [mac.id: offered.joined(separator: "\n")])
    }

    private static func webPages(_ devices: [Device]) -> Note? {
        // A page with a title is one a person can open; a bare server name is only a program answering.
        let found = devices.filter { device in device.evidence.contains { $0.source == .web && $0.key == "title" } }
        guard !found.isEmpty else { return nil }
        return Note(
            topic: .webPages,
            title: found.count == 1 ? "1 device has a web page of its own" : "\(found.count) devices have a web page of their own",
            detail: "\(names(found)). Anyone on this network can open \(found.count == 1 ? "it" : "them"). "
                + "Most ask for a password next; one that doesn't is worth knowing about.",
            devices: found.map(\.id), caption: found.count == 1 ? "has a web page" : "have a web page",
            hint: found.count == 1 ? "Anyone on this network can open it." : "Anyone on this network can open them.")
    }

    private static func arrivals(_ devices: [Device], _ new: Set<String>) -> Note? {
        let found = devices.filter { new.contains($0.id) }
        guard !found.isEmpty else { return nil }
        return Note(
            topic: .arrivals,
            title: found.count == 1 ? "1 device is new since last time" : "\(found.count) devices are new since last time",
            detail: "\(names(found)). \(found.count == 1 ? "It stands" : "They stand") on the New tray until picked.",
            devices: found.map(\.id), caption: "new since last time", hint: "Not here the last time the app looked.")
    }

    /// `back` is how long each returned device was gone, from the network's history.
    private static func returned(_ devices: [Device], _ back: [String: TimeInterval]) -> Note? {
        let found = devices.filter { back[$0.id] != nil }
        guard !found.isEmpty else { return nil }
        var tags: [String: String] = [:]
        for device in found { tags[device.id] = Spans.words(back[device.id] ?? 0) }
        return Note(
            topic: .back,
            title: found.count == 1
                ? "\(found[0].displayName) is back after \(tags[found[0].id] ?? "a while") away."
                : "\(found.count) devices are back after a while away",
            detail: "\(names(found)). \(found.count == 1 ? "It was" : "They were") on this network before, went quiet for a day or more, "
                + "and answered again in the last day. The app only knows about the time it was open.",
            devices: found.map(\.id), caption: "back after a while", hint: "Gone a day or more, and answering again.", tags: tags)
    }

    private static func notAnswering(_ devices: [Device], _ thisMac: Set<IPv4>) -> Note? {
        let found = devices.filter { $0.lastReplyMs == nil && thisMac.isDisjoint(with: $0.addresses) }
        guard !found.isEmpty else { return nil }
        return Note(
            topic: .notAnswering,
            title: found.count == 1 ? "1 device is not answering" : "\(found.count) devices are not answering",
            detail: "\(names(found)). \(found.count == 1 ? "It had an address here before and is" : "They had addresses here before and are") "
                + "quiet now: switched off, asleep or away.",
            devices: found.map(\.id), caption: "not answering",
            hint: found.count == 1 ? "Was here before and is quiet now." : "Were here before and are quiet now.")
    }

    /// A device is slow when it takes several times as long as most, and long enough to notice.
    private static func slow(_ devices: [Device]) -> Note? {
        let answering = devices.compactMap { device in device.lastReplyMs.map { (device, $0) } }
        guard answering.count >= 4 else { return nil }
        let times = answering.map(\.1).sorted()
        let usual = times[times.count / 2]
        let found = answering.filter { $0.1 >= max(150, usual * 4) }
        guard !found.isEmpty, found.count * 3 <= answering.count else { return nil }
        let lines = found.map { "\($0.0.displayName) (\(Int($0.1.rounded())) ms)" }
        return Note(
            topic: .slow, title: found.count == 1 ? "1 device answers slowly" : "\(found.count) devices answer slowly",
            detail: "\(listed(lines, most: 3)). Most here answer in about \(Int(usual.rounded())) ms. "
                + "A slow answer usually means a weak Wi-Fi signal or a device that sleeps to save power.",
            devices: found.map(\.0.id), caption: "slow to answer",
            hint: found.count == 1 ? "Takes a long time to answer." : "Take a long time to answer.",
            tags: Dictionary(found.map { ($0.0.id, "\(Int($0.1.rounded())) ms") }, uniquingKeysWith: { first, _ in first }))
    }

    private static func silent(_ devices: [Device]) -> Note? {
        let found = devices.filter { $0.effectiveKind == .unknown && $0.deviceName == nil && $0.userName == nil }
        guard !found.isEmpty else { return nil }
        return Note(
            topic: .silent,
            title: found.count == 1 ? "1 device says nothing about itself" : "\(found.count) devices say nothing about themselves",
            detail: "\(found.count == 1 ? "It holds an address and announces" : "They hold an address and announce") nothing: no name, no kind. "
                + "Name one once and it stays named.",
            devices: found.map(\.id), caption: found.count == 1 ? "says nothing about itself" : "say nothing about themselves",
            hint: found.count == 1 ? "Holds an address and announces nothing." : "Hold an address and announce nothing.")
    }

    // MARK: Wording

    private static func names(_ devices: [Device]) -> String { listed(devices.map(\.displayName), most: 3) }

    /// "A", "A and B", "A, B and C", and past `most`: "A, B, C and 3 more".
    private static func listed(_ items: [String], most: Int) -> String {
        if items.count > most { return items.prefix(most).joined(separator: ", ") + " and \(items.count - most) more" }
        return joined(items)
    }

    private static func joined(_ items: [String]) -> String {
        guard items.count > 1, let last = items.last else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }
}
