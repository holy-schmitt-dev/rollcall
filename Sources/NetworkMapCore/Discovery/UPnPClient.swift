import Darwin
import Foundation

/// A device that answered a UPnP search, with its description when it serves one itself.
public struct UPnPDevice: Sendable, Equatable {
    public let address: IPv4
    public let reply: SSDPReply
    public let description: UPnPDescription?

    public init(address: IPv4, reply: SSDPReply, description: UPnPDescription?) {
        self.address = address
        self.reply = reply
        self.description = description
    }
}

public protocol UPnPDiscovering: Sendable {
    func discover(timeout: Duration) async -> [UPnPDevice]
}

public struct LiveUPnPClient: UPnPDiscovering {
    public init() {}

    public func discover(timeout: Duration) async -> [UPnPDevice] {
        // Where the Mac is when the answers are in: an answer from anywhere else is not followed up.
        let heard = await SocketKit.offload { Self.search(timeout: timeout) }
        let subnet = Subnet.current()
        let replies = Self.replies(from: heard, within: subnet)
        var devices: [UPnPDevice] = []
        var seen: Set<String> = []
        for (sender, reply) in replies where seen.insert("\(sender)|\(reply.location?.absoluteString ?? "")").inserted {
            guard devices.count < 48 else { break }
            var description: UPnPDescription?
            if let url = Self.descriptionURL(reply, sender: sender, within: subnet) {
                description = Self.description(in: await LocalHTTP.request(url))
            }
            devices.append(UPnPDevice(address: sender, reply: reply, description: description))
        }
        return devices
    }

    /// The description in what a device sent back, if it sent one.
    static func description(in fetched: HTTPReply?) -> UPnPDescription? {
        // 206: the answer some devices give to a request that asks for no more than a set number of bytes.
        guard let fetched, fetched.status == 200 || fetched.status == 206 else { return nil }
        return UPnPDescription.parse(fetched.body)
    }

    /// Only answers from the network the Mac is on are kept. A search goes to a multicast group, and
    /// anything that can reach the Mac may answer it; an answer from elsewhere must not make the app
    /// open a connection there.
    static func replies(from heard: [(IPv4, SSDPReply)], within subnet: Subnet?) -> [(IPv4, SSDPReply)] {
        guard let subnet else { return [] }
        return heard.filter { subnet.contains($0.0) }
    }

    /// As below, and only when the device that answered is on the network the Mac is on.
    static func descriptionURL(_ reply: SSDPReply, sender: IPv4, within subnet: Subnet?) -> URL? {
        guard let subnet, subnet.contains(sender) else { return nil }
        return descriptionURL(reply, sender: sender)
    }

    /// A description is only fetched from the device that answered: a device must not be able
    /// to point the app at another machine or at the internet.
    static func descriptionURL(_ reply: SSDPReply, sender: IPv4) -> URL? {
        guard let url = reply.location, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host() == sender.description
        else { return nil }
        return url
    }

    private static func search(timeout: Duration) -> [(IPv4, SSDPReply)] {
        guard let descriptor = SocketKit.datagramSocket(sendingFrom: Subnet.current()?.own) else { return [] }
        defer { close(descriptor) }
        let question = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: ssdp:all\r\n\r\n"
        let group = IPv4(value: (239 << 24) | (255 << 16) | (255 << 8) | 250)
        guard SocketKit.send(Array(question.utf8), on: descriptor, to: group, port: 1900) > 0 else { return [] }
        var replies: [(IPv4, SSDPReply)] = []
        let deadline = ContinuousClock.now + timeout
        while replies.count < 512, let datagram = SocketKit.receive(on: descriptor, until: deadline) {
            if let reply = SSDPReply.parse(Data(datagram.bytes)) { replies.append((datagram.sender, reply)) }
        }
        return replies
    }
}
