import Darwin
import Foundation

/// What the router says about its internet connection and the ports opened through it.
public struct RouterReport: Sendable, Equatable {
    public let connected: Bool?
    public let mappings: [PortMapping]

    public init(connected: Bool?, mappings: [PortMapping]) {
        self.connected = connected
        self.mappings = mappings
    }
}

public protocol RouterAsking: Sendable {
    func report(from device: UPnPDevice) async -> RouterReport?
}

public struct LiveRouterClient: RouterAsking {
    /// The only questions the app can put to a router. Both only read.
    private enum Question: String {
        case status = "GetStatusInfo"
        case portEntry = "GetGenericPortMappingEntry"
    }

    public init() {}

    public func report(from device: UPnPDevice) async -> RouterReport? {
        guard let base = LiveUPnPClient.descriptionURL(device.reply, sender: device.address, within: Subnet.current()),
              let service = device.description?.services.first(where: {
                  $0.type.contains(":WANIPConnection:") || $0.type.contains(":WANPPPConnection:")
              }),
              let control = URL(string: service.controlURL, relativeTo: base)?.absoluteURL,
              control.host() == device.address.description
        else { return nil }

        func ask(_ question: Question, _ arguments: String = "") async -> Data? {
            let envelope = """
                <?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" \
                s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>\
                <u:\(question.rawValue) xmlns:u="\(service.type)">\(arguments)</u:\(question.rawValue)></s:Body></s:Envelope>
                """
            let headers = ["Content-Type": "text/xml; charset=\"utf-8\"", "SOAPAction": "\"\(service.type)#\(question.rawValue)\""]
            return await LocalHTTP.request(
                control, method: "POST", headers: headers, body: Data(envelope.utf8), timeout: Self.patience)?.body
        }

        let deadline = ContinuousClock.now + Self.budget
        guard let status = await ask(.status) else { return nil }
        let mappings = await Self.entries(until: deadline) { index in
            await ask(.portEntry, "<NewPortMappingIndex>\(index)</NewPortMappingIndex>")
        }
        return RouterReport(connected: RouterReplies.isConnected(status), mappings: mappings)
    }

    /// Home routers answer questions about themselves slowly: about five seconds each on the one this was built against.
    static let patience: Duration = .seconds(8)
    /// The whole report gets this long, however many ports the router lists.
    static let budget: Duration = .seconds(40)

    /// Reads the router's list of opened ports one entry at a time until it has no more, 64 were read, or time is up.
    static func entries(until deadline: ContinuousClock.Instant, ask: (Int) async -> Data?) async -> [PortMapping] {
        var mappings: [PortMapping] = []
        for index in 0..<64 where ContinuousClock.now < deadline {
            guard let reply = await ask(index), let entry = RouterReplies.portMappings(reply).first else { break }
            mappings.append(entry)
        }
        return mappings
    }
}

public protocol RouterNaming: Sendable {
    /// The name a device registered with the router. The question goes to the router and nowhere else.
    func name(of address: IPv4, askingRouter router: IPv4) async -> String?
}

public struct LiveRouterNames: RouterNaming {
    private let port: Int

    public init(port: Int = 53) { self.port = port }

    public func name(of address: IPv4, askingRouter router: IPv4) async -> String? {
        let port = port
        return await SocketKit.offload {
            guard let descriptor = SocketKit.datagramSocket(sendingFrom: nil) else { return nil }
            defer { close(descriptor) }
            let identifier = UInt16.random(in: 1...UInt16.max)
            let question = DNSMessage.query(DNSMessage.reverseName(for: address), type: DNSMessage.pointer, id: identifier)
            guard SocketKit.send([UInt8](question), on: descriptor, to: router, port: port) > 0 else { return nil }
            let deadline = ContinuousClock.now + .seconds(1)
            while let datagram = SocketKit.receive(on: descriptor, until: deadline) {
                let bytes = datagram.bytes
                guard datagram.sender == router, bytes.count > 12,
                      bytes[0] == UInt8(identifier >> 8), bytes[1] == UInt8(identifier & 0xFF)
                else { continue }
                for record in DNSMessage.records(in: Data(bytes)) {
                    if case .pointer(let name) = record.data, !name.isEmpty { return name }
                }
                return nil
            }
            return nil
        }
    }
}

public protocol AccessChecking: Sendable {
    /// False while macOS is refusing this app the local network (the user has not allowed it yet).
    func localNetworkAllowed() async -> Bool
}

public struct LiveAccessCheck: AccessChecking {
    public init() {}

    public func localNetworkAllowed() async -> Bool {
        await SocketKit.offload {
            guard let descriptor = SocketKit.datagramSocket(sendingFrom: Subnet.current()?.own) else { return true }
            defer { close(descriptor) }
            let question = [UInt8](DNSMessage.query("_services._dns-sd._udp.local", type: DNSMessage.pointer, id: 0))
            let sent = SocketKit.send(question, on: descriptor, to: IPv4(value: (224 << 24) | 251), port: 5353)
            return sent > 0 || errno != EHOSTUNREACH
        }
    }
}
