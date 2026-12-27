import Foundation

/// The line a service sent when a connection opened.
struct Greeting: Sendable, Equatable {
    let port: Int
    let text: String
}

/// One thing a source found out.
enum Finding: Sendable {
    case neighbour(NeighbourEntry)
    /// `milliseconds` is nil when the address did not answer.
    case ping(IPv4, milliseconds: Double?)
    case service(ServiceRecord, addresses: [IPv4])
    case upnp(UPnPDevice)
    case routerName(IPv4, String)
    case ports(IPv4, [Int])
    case web(IPv4, [WebHead])
    case greetings(IPv4, [Greeting])
    /// A device saved from an earlier session.
    case remembered(Device)
}

/// Keeps one entry per device while findings arrive in any order. A device is keyed by its hardware
/// address when known, else by the host name it announces, else by its address, and is re-keyed as
/// more is learned without losing its evidence, its first-seen time or what the user called it.
struct DeviceMerger {
    static let evidenceLimit = 500

    private let registry: MakerRegistry
    private var byID: [String: Device] = [:]
    private var owner: [IPv4: String] = [:]
    private var hostOwner: [String: String] = [:]
    /// When each Bonjour host name last announced itself, to tell one device with two names from an
    /// address that has passed to another device.
    private var hostHeard: [String: Date] = [:]
    /// Devices answer the listener's questions about every minute. A name silent for longer than this
    /// has left the address it was at.
    static let nameTrust: TimeInterval = 300

    /// Every address this Mac has on the network. A finding at one of them is about the same machine.
    var ownAddresses: Set<IPv4> = []

    init(registry: MakerRegistry) { self.registry = registry }

    /// Every device, lowest address first.
    var devices: [Device] {
        byID.values.sorted { left, right in
            let first = left.addresses.min()?.value ?? .max
            let second = right.addresses.min()?.value ?? .max
            return first == second ? left.id < right.id : first < second
        }
    }

    var addresses: [IPv4] { owner.keys.sorted() }

    func device(at address: IPv4) -> Device? { owner[address].flatMap { byID[$0] } }

    mutating func merge(_ finding: Finding, at now: Date) {
        switch finding {
        case .neighbour(let entry):
            guard let hardware = entry.hardwareAddress else { return }
            update([entry.address], hardware: hardware, host: nil, seen: true, at: now) { _ in }
        case .ping(let address, let milliseconds):
            guard milliseconds != nil || owner[address] != nil else { return }
            update([address], hardware: nil, host: nil, seen: milliseconds != nil, at: now) { $0.lastReplyMs = milliseconds }
        case .service(let record, let addresses):
            guard !addresses.isEmpty else { return }
            defer { if let host = record.host { hostHeard[host.lowercased()] = now } }
            update(addresses, hardware: nil, host: record.host, seen: true, at: now) {
                Self.replace(.bonjour, from: EvidenceBuilder.origin(of: record), with: EvidenceBuilder.service(record), in: &$0)
            }
        case .upnp(let device):
            update([device.address], hardware: nil, host: nil, seen: true, at: now) {
                Self.replace(.upnp, from: EvidenceBuilder.origin(of: device), with: EvidenceBuilder.upnp(device), in: &$0)
            }
        case .routerName(let address, let name):
            guard owner[address] != nil else { return }
            update([address], hardware: nil, host: nil, seen: false, at: now) {
                Self.replace(.routerName, with: EvidenceBuilder.routerName(name), in: &$0)
            }
        case .ports(let address, let ports):
            guard owner[address] != nil else { return }
            update([address], hardware: nil, host: nil, seen: false, at: now) {
                $0.openPorts = ports.sorted()
                Self.replace(.port, with: EvidenceBuilder.openPorts(ports.sorted()), in: &$0)
            }
        case .web(let address, let heads):
            guard owner[address] != nil else { return }
            update([address], hardware: nil, host: nil, seen: false, at: now) {
                Self.replace(.web, with: heads.flatMap(EvidenceBuilder.web), in: &$0)
            }
        case .greetings(let address, let greetings):
            guard owner[address] != nil else { return }
            update([address], hardware: nil, host: nil, seen: false, at: now) {
                Self.replace(.greeting, with: greetings.flatMap { EvidenceBuilder.greeting($0.text, port: $0.port) }, in: &$0)
            }
        case .remembered(let device):
            adopt(device, at: now)
        }
    }

    /// What the owner says about a device: its name, what it is, and who made it. Nil takes one back.
    mutating func rename(_ id: String, to name: String?, kind: DeviceKind?, maker: String?) {
        guard var device = byID[id] else { return }
        device.userName = name
        device.userKind = kind
        device.userMaker = maker
        identify(&device)
        byID[id] = device
    }

    mutating func forget(_ id: String) { remove(id) }

    // MARK: Merging

    private mutating func update(
        _ addresses: [IPv4], hardware: HardwareAddress?, host: String?, seen: Bool, at now: Date,
        _ change: (inout Device) -> Void
    ) {
        // This Mac may be on the network twice, by Wi-Fi and by cable: what is found at one of its
        // addresses is about the machine at all of them.
        var addresses = addresses
        let isThisMac = addresses.contains(where: ownAddresses.contains)
        if isThisMac {
            for address in ownAddresses.sorted() where !addresses.contains(address) { addresses.append(address) }
        }
        // This Mac also has a hardware address for each way it is connected, and any of them is this
        // machine: a second one is not another device moving in. It keeps the first it was known by.
        let found = hardware
        let hardware = isThisMac ? nil : found

        // Which known devices is this finding about?
        var ids: [String] = []
        var known = hardware
        if let hardware, byID[hardware.description] != nil { ids.append(hardware.description) }
        if let host, let id = hostOwner[host.lowercased()], byID[id] != nil, !ids.contains(id) {
            ids.append(id)
            known = known ?? byID[id]?.hardwareAddress
        }
        for address in addresses {
            guard let id = owner[address], let candidate = byID[id], !ids.contains(id) else { continue }
            let theirHosts = Self.hostNames(of: candidate)
            let sameHardware = candidate.hardwareAddress != nil && candidate.hardwareAddress == known
            let otherHardware = candidate.hardwareAddress != nil && known != nil && !sameHardware
            // Another host name at the address is another device, unless the one already there is still
            // announcing: some devices go by two names.
            let stillAnnouncing = theirHosts.contains { name in
                hostHeard[name].map { now.timeIntervalSince($0) <= Self.nameTrust } ?? false
            }
            let otherHost = host.map { !theirHosts.isEmpty && !theirHosts.contains($0.lowercased()) && !stillAnnouncing } ?? false
            if otherHardware || (otherHost && !sameHardware) {
                // The address has passed to a different device.
                byID[id]?.addresses.removeAll { $0 == address }
                owner[address] = nil
                continue
            }
            known = known ?? candidate.hardwareAddress
            ids.append(id)
        }

        var device = ids.first.flatMap { byID[$0] } ?? Device(id: "", firstSeen: now, lastSeen: now)
        for id in ids.dropFirst() {
            if let other = byID[id] { Self.fold(other, into: &device) }
        }
        for id in ids { remove(id) }

        if let hardware { device.hardwareAddress = hardware }
        if isThisMac, device.hardwareAddress == nil { device.hardwareAddress = found }
        if host != nil, !device.addresses.isEmpty, Set(device.addresses).isDisjoint(with: addresses) {
            device.addresses = addresses  // the host's address records say it has moved
        } else {
            for address in addresses where !device.addresses.contains(address) { device.addresses.append(address) }
        }
        device.addresses.sort()
        change(&device)
        if seen { device.lastSeen = max(device.lastSeen, now) }
        identify(&device)
        device.id = Self.key(for: device)
        insert(device)
    }

    /// How long a device's last address is taken to still be its own. Home routers hand addresses out for about a day.
    static let addressTrust: TimeInterval = 86_400

    private mutating func adopt(_ remembered: Device, at now: Date) {
        var remembered = remembered
        remembered.lastReplyMs = nil
        let match = byID[remembered.id] != nil ? remembered.id : Self.hostNames(of: remembered).compactMap { hostOwner[$0] }.first
        if let match, var device = byID[match] {
            remove(match)
            device.firstSeen = min(device.firstSeen, remembered.firstSeen)
            device.userName = device.userName ?? remembered.userName
            device.userKind = device.userKind ?? remembered.userKind
            device.userMaker = device.userMaker ?? remembered.userMaker
            Self.add(remembered.evidence, to: &device)
            identify(&device)
            device.id = Self.key(for: device)
            insert(device)
        } else {
            // Its last address may be held by a device seen this session: the same one, known so far
            // by less, or a different one that has been given the address since. It is taken for the
            // same one only while the address is still fresh or both say the same about themselves.
            let hasIdentity = remembered.hardwareAddress != nil || !Self.hostNames(of: remembered).isEmpty
            let fresh = now.timeIntervalSince(remembered.lastSeen) <= Self.addressTrust
            let holders = Set(remembered.addresses.compactMap { owner[$0] })
            if hasIdentity, holders.count == 1, let holder = holders.first, var device = byID[holder],
               Self.couldBeSame(device, remembered), fresh || Self.sayTheSame(device, remembered) {
                remove(holder)
                Self.fold(remembered, into: &device)
                identify(&device)
                device.id = Self.key(for: device)
                insert(device)
            } else {
                remembered.addresses.removeAll { owner[$0] != nil }
                // A device that can be recognised when it shows up again does not need to claim a stale address.
                if hasIdentity, !fresh { remembered.addresses = [] }
                // A device known only by an address that now belongs to another has nothing left to be known by.
                if hasIdentity || !remembered.addresses.isEmpty {
                    // What it is was worked out by the rules of the day it was saved. Work it out again.
                    identify(&remembered)
                    insert(remembered)
                }
            }
        }
    }

    private func identify(_ device: inout Device) {
        // The owner's word for who made it outranks anything the device or its address says.
        device.maker = device.userMaker.flatMap { MakerResolver.brand(typed: $0, registry: registry) }
            ?? MakerResolver.maker(hardwareAddress: device.hardwareAddress, evidence: device.evidence, registry: registry)
        device.partMaker = MakerResolver.partMaker(hardwareAddress: device.hardwareAddress, evidence: device.evidence, registry: registry)
        let verdict = KindRules.kind(from: device.evidence)
        device.kind = verdict?.kind ?? .unknown
        device.kindIsGuess = verdict?.isGuess ?? false
        // A device that says nothing, from a company that makes one kind of thing, is probably that.
        if verdict == nil, let kind = MakerResolver.onlyKind(madeBy: device.maker) {
            device.kind = kind
            device.kindIsGuess = true
        }
        device.deviceName = Naming.deviceName(from: device.evidence)
        device.model = Naming.model(from: device.evidence)
    }

    private mutating func insert(_ device: Device) {
        var device = device
        if let existing = byID[device.id] {
            remove(existing.id)
            Self.fold(existing, into: &device)
        }
        byID[device.id] = device
        for address in device.addresses { owner[address] = device.id }
        for host in Self.hostNames(of: device) { hostOwner[host] = device.id }
    }

    private mutating func remove(_ id: String) {
        guard let device = byID.removeValue(forKey: id) else { return }
        for address in device.addresses where owner[address] == id { owner[address] = nil }
        for host in Self.hostNames(of: device) where hostOwner[host] == id { hostOwner[host] = nil }
    }

    /// False when the two carry identities that cannot belong to one device.
    private static func couldBeSame(_ live: Device, _ remembered: Device) -> Bool {
        if let one = live.hardwareAddress, let other = remembered.hardwareAddress, one != other { return false }
        let liveHosts = Set(hostNames(of: live))
        let oldHosts = Set(hostNames(of: remembered))
        return liveHosts.isEmpty || oldHosts.isEmpty || !liveHosts.isDisjoint(with: oldHosts)
    }

    /// True when both state the same thing few other devices would: a UPnP identifier or a UPnP name.
    private static func sayTheSame(_ live: Device, _ remembered: Device) -> Bool {
        func stated(_ device: Device, _ key: String) -> Set<String> {
            Set(device.evidence.filter { $0.source == .upnp && $0.key == key && !$0.value.isEmpty }.map(\.value))
        }
        return ["udn", "friendlyName"].contains { !stated(live, $0).isDisjoint(with: stated(remembered, $0)) }
    }

    private static func fold(_ other: Device, into device: inout Device) {
        device.firstSeen = min(device.firstSeen, other.firstSeen)
        device.lastSeen = max(device.lastSeen, other.lastSeen)
        device.hardwareAddress = device.hardwareAddress ?? other.hardwareAddress
        device.userName = device.userName ?? other.userName
        device.userKind = device.userKind ?? other.userKind
        device.userMaker = device.userMaker ?? other.userMaker
        device.lastReplyMs = device.lastReplyMs ?? other.lastReplyMs
        if device.openPorts.isEmpty { device.openPorts = other.openPorts }
        for address in other.addresses where !device.addresses.contains(address) { device.addresses.append(address) }
        add(other.evidence, to: &device)
    }

    private static func add(_ items: [Evidence], to device: inout Device) {
        var present = Set(device.evidence)
        for item in items where device.evidence.count < evidenceLimit && present.insert(item).inserted {
            device.evidence.append(item)
        }
    }

    /// For the sources that say one thing at a time (the router's name for it, its open ports, its pages).
    /// They are small by nature, so they are kept even when a chatty device has filled the list.
    private static func replace(_ source: EvidenceSource, with items: [Evidence], in device: inout Device) {
        device.evidence.removeAll { $0.source == source }
        var present = Set(device.evidence)
        for item in items where present.insert(item).inserted { device.evidence.append(item) }
    }

    /// Puts what one announcement says now in the place of what it said before, so a device that keeps
    /// changing a value (or is renamed) does not pile up everything it ever said.
    private static func replace(_ source: EvidenceSource, from origin: String, with items: [Evidence], in device: inout Device) {
        func isStale(_ item: Evidence) -> Bool { item.source == source && (item.origin == origin || item.origin == nil) }
        let place = device.evidence.firstIndex(where: isStale) ?? device.evidence.count
        device.evidence.removeAll(where: isStale)
        var present = Set(device.evidence)
        let fresh = items.filter { present.insert($0).inserted }
        let room = max(0, evidenceLimit - device.evidence.count)
        device.evidence.insert(contentsOf: fresh.prefix(room), at: min(place, device.evidence.count))
    }

    private static func hostNames(of device: Device) -> [String] {
        device.evidence.filter { $0.source == .bonjour && $0.key == "host" }.map { $0.value.lowercased() }
    }

    private static func key(for device: Device) -> String {
        if let hardware = device.hardwareAddress { return hardware.description }
        let hosts = hostNames(of: device)
        if device.id.hasPrefix("host:"), hosts.contains(String(device.id.dropFirst(5))) { return device.id }
        if let host = hosts.first { return "host:" + host }
        if device.id.hasPrefix("ip:"), let held = IPv4(String(device.id.dropFirst(3))), device.addresses.contains(held) {
            return device.id
        }
        if let lowest = device.addresses.min() { return "ip:\(lowest)" }
        return device.id.isEmpty ? "ip:unknown" : device.id
    }
}
