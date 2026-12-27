import Foundation

/// One service a device advertises over Bonjour, with whatever is known about it so far.
public struct ServiceRecord: Sendable, Equatable {
    public let name: String
    public let type: String
    public let host: String?
    public let addresses: [IPv4]
    public let port: Int?
    public let text: [String: String]

    public init(name: String, type: String, host: String?, addresses: [IPv4], port: Int?, text: [String: String]) {
        self.name = name
        self.type = type
        self.host = host
        self.addresses = addresses
        self.port = port
        self.text = text
    }
}

/// Turns the stream of multicast DNS records into services. It holds no sockets: it is told what
/// arrived and answers with what changed and what to ask next.
///
/// A service is reported only at the address its own host record gives, never at the address of
/// whoever sent the packet: an Apple TV answers on behalf of sleeping Macs.
struct ServiceAssembler {
    struct Question: Hashable, Sendable {
        let name: String
        let type: UInt16
    }

    struct Outcome {
        var records: [ServiceRecord] = []
        var questions: [Question] = []
    }

    private struct Instance {
        var name: String
        var type: String
        var host: String?
        var port: Int?
        var text: [String: String] = [:]
        var hasText = false
    }

    private static let listing = "_services._dns-sd._udp.local"
    private static let limit = 2000
    /// Every type is asked about again each minute, so one device must not be able to invent thousands.
    private static let typeLimit = 200
    /// A device has one or two addresses on a network. More in one message is not a description of one device.
    private static let addressesPerHost = 4

    private var instances: [String: Instance] = [:]
    private var hosts: [String: Set<IPv4>] = [:]
    private var types: [String: String] = [:]
    private var asked: Set<Question> = []
    private var emitted: [String: ServiceRecord] = [:]

    /// Every service type heard so far, such as `_airplay._tcp`.
    var typeNames: [String] { types.values.sorted() }

    /// Lets unanswered questions be asked again; multicast answers get lost.
    mutating func forgetQuestions() { asked = [] }

    mutating func absorb(_ records: [DNSRecord], from sender: IPv4) -> Outcome {
        var outcome = Outcome()
        var located: [String: [IPv4]] = [:]
        for record in records {
            let name = record.name.lowercased()
            switch record.data {
            case .pointer(let target):
                if name == Self.listing {
                    guard target.hasPrefix("_"), let type = Self.typeName(in: target) else { continue }
                    let isNew = types[type.lowercased()] == nil
                    guard remember(type) else { continue }
                    if isNew { ask(Question(name: type + ".local", type: DNSMessage.pointer), &outcome) }
                } else if name.hasPrefix("_"), let type = Self.typeName(in: record.name) {
                    let suffix = "." + name
                    guard target.lowercased().hasSuffix(suffix), target.count > suffix.count else { continue }
                    let key = target.lowercased()
                    guard remember(type) else { continue }
                    if instances[key] == nil, instances.count < Self.limit {
                        instances[key] = Instance(name: String(target.dropLast(suffix.count)), type: type)
                    }
                }
            case .service(let host, let port):
                guard let key = instanceKey(for: record.name) else { continue }
                instances[key]?.host = host
                instances[key]?.port = port
            case .text(let fields):
                guard let key = instanceKey(for: record.name) else { continue }
                instances[key]?.text = fields
                instances[key]?.hasText = true
            case .address(let address):
                var addresses = located[name] ?? []
                if addresses.count < Self.addressesPerHost, !addresses.contains(address) { addresses.append(address) }
                located[name] = addresses
            case .other:
                continue
            }
        }

        // A host's address records in one message say where it is now, in place of where it was.
        for (host, addresses) in located where hosts[host] != nil || hosts.count < Self.limit {
            hosts[host] = Set(addresses)
        }

        for key in instances.keys.sorted() {
            guard let instance = instances[key] else { continue }
            let fullName = "\(instance.name).\(instance.type).local"
            let describesAnother = instance.type.lowercased() == "_device-info._tcp"
            if instance.host == nil, !describesAnother { ask(Question(name: fullName, type: DNSMessage.service), &outcome) }
            if !instance.hasText { ask(Question(name: fullName, type: DNSMessage.text), &outcome) }
            guard let host = instance.host ?? (describesAnother ? siblingHost(of: instance) : nil) else { continue }
            let known = hosts[host.lowercased()]?.sorted() ?? []
            guard !known.isEmpty else {
                ask(Question(name: host, type: DNSMessage.address), &outcome)
                continue
            }
            let record = ServiceRecord(
                name: instance.name, type: instance.type, host: host, addresses: known, port: instance.port, text: instance.text)
            if emitted[key] != record {
                emitted[key] = record
                outcome.records.append(record)
            }
        }
        return outcome
    }

    /// Device information has no host of its own; it belongs to the service that shares its name.
    private func siblingHost(of instance: Instance) -> String? {
        instances.keys.sorted().lazy.compactMap { instances[$0] }.first { $0.name == instance.name && $0.host != nil }?.host
    }

    private mutating func ask(_ question: Question, _ outcome: inout Outcome) {
        if asked.insert(question).inserted { outcome.questions.append(question) }
    }

    /// The key of the instance a service or text record belongs to, creating it when the pointer was never heard.
    private mutating func instanceKey(for name: String) -> String? {
        let key = name.lowercased()
        if instances[key] != nil { return key }
        let labels = name.split(separator: ".").map(String.init)
        guard let index = Self.typeIndex(in: labels), index >= 1, instances.count < Self.limit else { return nil }
        let type = labels[index] + "." + labels[index + 1]
        guard remember(type) else { return nil }
        instances[key] = Instance(name: labels[0..<index].joined(separator: "."), type: type)
        return key
    }

    /// False when the type is new and there is no room left for another.
    private mutating func remember(_ type: String) -> Bool {
        let key = type.lowercased()
        guard types[key] != nil || types.count < Self.typeLimit else { return false }
        types[key] = type
        return true
    }

    /// `_airplay._tcp` from `_airplay._tcp.local`.
    private static func typeName(in name: String) -> String? {
        let labels = name.split(separator: ".").map(String.init)
        guard typeIndex(in: labels) == 0 else { return nil }
        return labels[0] + "." + labels[1]
    }

    private static func typeIndex(in labels: [String]) -> Int? {
        guard labels.count >= 2 else { return nil }
        return (0..<(labels.count - 1)).last { index in
            labels[index].hasPrefix("_") && ["_tcp", "_udp"].contains(labels[index + 1].lowercased())
        }
    }
}
