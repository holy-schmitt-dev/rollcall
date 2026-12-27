import Foundation
import Testing
@testable import NetworkMapCore

// MARK: Hand-built DNS messages

func labels(_ name: String) -> [UInt8] {
    var bytes: [UInt8] = []
    for label in name.split(separator: ".") {
        bytes.append(UInt8(label.utf8.count))
        bytes += Array(label.utf8)
    }
    return bytes + [0]
}

func record(name: [UInt8], type: UInt16, data: [UInt8]) -> [UInt8] {
    name + [UInt8(type >> 8), UInt8(type & 0xFF), 0, 1, 0, 0, 0, 120, UInt8(data.count >> 8), UInt8(data.count & 0xFF)] + data
}

func header(answers: Int) -> [UInt8] { [0, 0, 0x84, 0, 0, 0, 0, UInt8(answers), 0, 0, 0, 0] }

func strings(_ items: [[UInt8]]) -> [UInt8] { items.flatMap { [UInt8($0.count)] + $0 } }

/// One Apple TV announcing AirPlay: a pointer, a service, a text record and an address,
/// with the instance name compressed the way real devices send it.
let appleTV: [UInt8] = {
    let type = labels("_airplay._tcp.local")                      // at offset 12
    let instanceAt = UInt8(12 + type.count + 10)                  // where the pointer's data starts
    let instance: [UInt8] = [11] + Array("Family Room".utf8) + [0xC0, 12]
    let text = strings([Array("model=AppleTV14,1".utf8), Array("osvers=27.2.1".utf8), Array("flag".utf8), Array("k=".utf8) + [0xFF, 0xFE]])
    return header(answers: 4)
        + record(name: type, type: 12, data: instance)
        + record(name: [0xC0, instanceAt], type: 33, data: [0, 0, 0, 0, 0x1B, 0x58] + labels("Family-Room.local"))
        + record(name: [0xC0, instanceAt], type: 16, data: text)
        + record(name: labels("Family-Room.local"), type: 1, data: [192, 168, 1, 217])
}()

@Suite struct DNSMessageTests {
    @Test func decodesEachKindOfRecordExactly() throws {
        let records = DNSMessage.records(in: Data(appleTV))
        let instance = "Family Room._airplay._tcp.local"
        #expect(records == [
            DNSRecord(name: "_airplay._tcp.local", type: DNSMessage.pointer, data: .pointer(instance)),
            DNSRecord(name: instance, type: DNSMessage.service, data: .service(host: "Family-Room.local", port: 7000)),
            DNSRecord(name: instance, type: DNSMessage.text,
                      data: .text(["model": "AppleTV14,1", "osvers": "27.2.1", "flag": "", "k": "fffe"])),
            DNSRecord(name: "Family-Room.local", type: DNSMessage.address, data: .address(try #require(IPv4("192.168.1.217")))),
        ])
    }

    @Test func aMessageCutAnywhereGivesTheRecordsBeforeTheCut() {
        let whole = DNSMessage.records(in: Data(appleTV))
        for cut in 0..<appleTV.count {
            let partial = DNSMessage.records(in: Data(appleTV[0..<cut]))
            #expect(partial == Array(whole.prefix(partial.count)), "cut at \(cut)")
        }
    }

    @Test func aNameThatPointsAtItselfDoesNotHang() {
        let loop = header(answers: 1) + record(name: [0xC0, 12], type: 12, data: [0xC0, 12])
        #expect(DNSMessage.records(in: Data(loop)).isEmpty)
    }

    @Test func aTextLengthPastTheEndStopsThere() {
        let text = [3] + Array("a=1".utf8) + [9] + Array("b=".utf8)
        let message = header(answers: 1) + record(name: labels("x.local"), type: 16, data: text)
        #expect(DNSMessage.records(in: Data(message)) == [DNSRecord(name: "x.local", type: 16, data: .text(["a": "1"]))])
    }

    @Test func buildsAMulticastQuestion() {
        let question = [UInt8](DNSMessage.query("_services._dns-sd._udp.local", type: DNSMessage.pointer, id: 0))
        #expect(Array(question.prefix(12)) == [0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0])
        #expect(Array(question.dropFirst(12)) == labels("_services._dns-sd._udp.local") + [0, 12, 0, 1])
    }

    @Test func aQuestionWithAnIdentifierAsksForRecursion() {
        let question = [UInt8](DNSMessage.query("20.1.168.192.in-addr.arpa", type: DNSMessage.pointer, id: 7))
        #expect(Array(question.prefix(4)) == [0, 7, 1, 0])
    }

    @Test func reverseNameIsTheAddressBackwards() throws {
        #expect(DNSMessage.reverseName(for: try #require(IPv4("192.168.1.20"))) == "20.1.168.192.in-addr.arpa")
    }

    @Test func realAnnouncementsParse() throws {
        var all: [DNSRecord] = []
        for path in try Fixture.files(in: "bonjour") { all += DNSMessage.records(in: try Fixture.data(path)) }
        #expect(all.count > 50)
        #expect(all.contains { $0.name.lowercased() == "_services._dns-sd._udp.local" && $0.type == DNSMessage.pointer })
        #expect(all.contains { if case .text(let fields) = $0.data { !fields.isEmpty } else { false } })
        #expect(all.contains { if case .service = $0.data { true } else { false } })
    }

    @Test func realRouterNameRepliesParse() throws {
        var named = 0
        for path in try Fixture.files(in: "names") {
            let records = DNSMessage.records(in: try Fixture.data(path))
            if records.contains(where: { if case .pointer = $0.data { true } else { false } }) { named += 1 }
        }
        #expect(named >= 10)
    }
}

@Suite struct NeighbourTableTests {
    static let sample = """
        ? (192.168.1.1) at d8:ec:5e:1:2:3 on en0 ifscope [ethernet]
        ? (192.168.1.77) at (incomplete) on en0 ifscope [ethernet]
        ? (192.168.1.255) at ff:ff:ff:ff:ff:ff on en0 ifscope [ethernet]
        mdns.mcast.net (224.0.0.251) at 1:0:5e:0:0:fb on en0 ifscope permanent [ethernet]
        ? (239.255.255.250) at 1:0:5e:7f:ff:fa on en0 ifscope permanent [ethernet]
        not a neighbour line
        """

    @Test func keepsRealNeighboursAndSkipsBroadcastAndMulticast() throws {
        #expect(NeighbourTable.parse(Self.sample) == [
            NeighbourEntry(address: try #require(IPv4("192.168.1.1")), hardwareAddress: HardwareAddress("d8:ec:5e:01:02:03")),
            NeighbourEntry(address: try #require(IPv4("192.168.1.77")), hardwareAddress: nil),
        ])
    }

    @Test func theRealCaptureParses() throws {
        let entries = NeighbourTable.parse(try Fixture.text("neighbours.txt"))
        #expect(entries.count >= 40)
        #expect(entries.contains { $0.hardwareAddress != nil })
    }
}

@Suite struct SSDPReplyTests {
    @Test func headerNamesMatchInAnyCase() throws {
        let reply = "HTTP/1.1 200 OK\r\nLocation: http://192.168.1.1:49152/IGDdevicedesc.xml\r\nserver: Linux/3.14.77, UPnP/1.0\r\nSt: upnp:rootdevice\r\nUSN: uuid:abc::upnp:rootdevice\r\n\r\n"
        let parsed = try #require(SSDPReply.parse(Data(reply.utf8)))
        #expect(parsed.location == URL(string: "http://192.168.1.1:49152/IGDdevicedesc.xml"))
        #expect(parsed.server == "Linux/3.14.77, UPnP/1.0")
        #expect(parsed.searchTarget == "upnp:rootdevice")
        #expect(parsed.usn == "uuid:abc::upnp:rootdevice")
    }

    @Test func somethingThatIsNotAReplyIsNil() {
        #expect(SSDPReply.parse(Data("hello".utf8)) == nil)
        #expect(SSDPReply.parse(Data([0xFF, 0xFE, 0x00])) == nil)
    }

    @Test func realRepliesParse() throws {
        let replies = try Fixture.files(in: "upnp").filter { $0.hasSuffix("reply.txt") }
        #expect(replies.count >= 4)
        for path in replies { #expect(SSDPReply.parse(try Fixture.data(path)) != nil, "\(path)") }
        let router = try #require(SSDPReply.parse(try Fixture.data("upnp/01-192.168.1.1-reply.txt")))
        #expect(router.location == URL(string: "http://192.168.1.1:49152/IGDdevicedesc.xml"))
    }
}

@Suite struct UPnPDescriptionTests {
    static let gateway = """
        <?xml version="1.0"?><root xmlns="urn:schemas-upnp-org:device-1-0"><device>
        <deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:2</deviceType>
        <friendlyName>Router</friendlyName><manufacturer>Linksys</manufacturer>
        <modelName>WHW03</modelName><modelNumber>2</modelNumber><UDN>uuid:1234</UDN>
        <deviceList><device><deviceType>urn:schemas-upnp-org:device:WANDevice:1</deviceType>
        <friendlyName>WAN side</friendlyName><serviceList><service>
        <serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>
        <controlURL>/ctl/IPConn</controlURL></service></serviceList></device></deviceList></device></root>
        """

    @Test func theOutermostDeviceDescribesIt() throws {
        let parsed = try #require(UPnPDescription.parse(Data(Self.gateway.utf8)))
        #expect(parsed.friendlyName == "Router")
        #expect(parsed.manufacturer == "Linksys")
        #expect(parsed.modelName == "WHW03")
        #expect(parsed.modelNumber == "2")
        #expect(parsed.deviceType == "urn:schemas-upnp-org:device:InternetGatewayDevice:2")
        #expect(parsed.udn == "uuid:1234")
    }

    @Test func servicesOfNestedDevicesAreFound() throws {
        let parsed = try #require(UPnPDescription.parse(Data(Self.gateway.utf8)))
        #expect(parsed.services == [.init(type: "urn:schemas-upnp-org:service:WANIPConnection:1", controlURL: "/ctl/IPConn")])
    }

    @Test func aTruncatedDescriptionIsNil() {
        #expect(UPnPDescription.parse(Data(Self.gateway.utf8.prefix(300))) == nil)
        #expect(UPnPDescription.parse(Data()) == nil)
    }

    @Test func realDescriptionsParse() throws {
        let router = try #require(UPnPDescription.parse(try Fixture.data("upnp/01-192.168.1.1-description.xml")))
        #expect(router.deviceType == "urn:schemas-upnp-org:device:InternetGatewayDevice:2")
        #expect(router.manufacturer == "Linksys")
        #expect(router.services.contains { $0.type.contains("WANIPConnection") && !$0.controlURL.isEmpty })
        let television = try #require(UPnPDescription.parse(try Fixture.data("upnp/04-192.168.1.216-description.xml")))
        #expect(television.manufacturer == "Sony Corporation")
    }
}

@Suite struct WebHeadTests {
    @Test func readsStatusServerAndTitle() throws {
        let page = "HTTP/1.1 200 OK\r\nServer: lighttpd/1.4.39\r\nContent-Type: text/html\r\n\r\n<html><head><TITLE>\n  Linksys   Smart Wi-Fi </TITLE>"
        #expect(WebHead.parse(Data(page.utf8)) == WebHead(status: 200, server: "lighttpd/1.4.39", title: "Linksys Smart Wi-Fi", redirect: nil))
    }

    @Test func reportsARedirectWithoutFollowingIt() {
        let page = "HTTP/1.1 302 Found\r\nlocation: /login\r\n\r\n"
        #expect(WebHead.parse(Data(page.utf8)) == WebHead(status: 302, server: nil, title: nil, redirect: "/login"))
    }

    @Test func aLongTitleIsCutAt120Characters() {
        let page = "HTTP/1.1 200 OK\r\n\r\n<title>" + String(repeating: "a", count: 300) + "</title>"
        #expect(WebHead.parse(Data(page.utf8))?.title?.count == 120)
    }

    @Test func aPageWithNoTitleHasNone() {
        #expect(WebHead.parse(Data("HTTP/1.1 200 OK\r\n\r\n<html><body>hi</body></html>".utf8))?.title == nil)
    }

    @Test(.timeLimit(.minutes(1))) func aHugePageIsOnlyReadToTheBound() {
        var page = Data("HTTP/1.1 200 OK\r\n\r\n".utf8)
        page.append(Data(repeating: UInt8(ascii: "x"), count: 10_000_000))
        page.append(Data("<title>too late</title>".utf8))
        #expect(WebHead.parse(page) == WebHead(status: 200, server: nil, title: nil, redirect: nil))
    }

    @Test func somethingThatIsNotHTTPIsNil() {
        #expect(WebHead.parse(Data("SSH-2.0-OpenSSH_9.6".utf8)) == nil)
    }

    @Test func realFrontPagesParse() throws {
        for path in try Fixture.files(in: "web") { #expect(WebHead.parse(try Fixture.data(path)) != nil, "\(path)") }
    }
}

@Suite struct RouterRepliesTests {
    static let oneEntry = """
        <s:Envelope><s:Body><u:GetGenericPortMappingEntryResponse>
        <NewRemoteHost></NewRemoteHost><NewExternalPort>51413</NewExternalPort><NewProtocol>TCP</NewProtocol>
        <NewInternalPort>51413</NewInternalPort><NewInternalClient>192.168.1.50</NewInternalClient>
        <NewEnabled>1</NewEnabled><NewPortMappingDescription>Transmission</NewPortMappingDescription>
        </u:GetGenericPortMappingEntryResponse></s:Body></s:Envelope>
        """

    @Test func readsOneMapping() throws {
        #expect(RouterReplies.portMappings(Data(Self.oneEntry.utf8)) == [
            PortMapping(externalPort: 51413, internalPort: 51413, internalClient: try #require(IPv4("192.168.1.50")),
                        proto: "TCP", description: "Transmission")
        ])
    }

    @Test func readsAListWrittenAsEscapedXML() {
        let list = "<NewPortListing>&lt;p:PortMappingEntry&gt;&lt;p:NewExternalPort&gt;80&lt;/p:NewExternalPort&gt;&lt;p:NewProtocol&gt;TCP&lt;/p:NewProtocol&gt;&lt;p:NewInternalPort&gt;8080&lt;/p:NewInternalPort&gt;&lt;p:NewInternalClient&gt;192.168.1.9&lt;/p:NewInternalClient&gt;&lt;p:NewDescription&gt;web&lt;/p:NewDescription&gt;&lt;/p:PortMappingEntry&gt;&lt;p:PortMappingEntry&gt;&lt;p:NewExternalPort&gt;443&lt;/p:NewExternalPort&gt;&lt;p:NewProtocol&gt;UDP&lt;/p:NewProtocol&gt;&lt;p:NewInternalPort&gt;443&lt;/p:NewInternalPort&gt;&lt;p:NewInternalClient&gt;192.168.1.9&lt;/p:NewInternalClient&gt;&lt;/p:PortMappingEntry&gt;</NewPortListing>"
        let mappings = RouterReplies.portMappings(Data(list.utf8))
        #expect(mappings.map(\.externalPort) == [80, 443])
        #expect(mappings.map(\.internalPort) == [8080, 443])
        #expect(mappings.map(\.proto) == ["TCP", "UDP"])
        #expect(mappings.map(\.description) == ["web", ""])
    }

    @Test func theRealEmptyListIsEmpty() throws {
        #expect(RouterReplies.portMappings(try Fixture.data("router/port-list.xml")).isEmpty)
    }

    @Test func readsWhetherTheRouterIsConnected() throws {
        #expect(RouterReplies.isConnected(try Fixture.data("router/status.xml")) == true)
        #expect(RouterReplies.isConnected(Data("<NewConnectionStatus>Disconnected</NewConnectionStatus>".utf8)) == false)
        #expect(RouterReplies.isConnected(try Fixture.data("router/port-list.xml")) == nil)
    }
}
