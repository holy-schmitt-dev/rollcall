import Foundation
import Testing
@testable import NetworkMapCore

private let localhost = IPv4("127.0.0.1")!

@Suite struct SubnetTests {
    @Test func sweepsTheWholeHomeSubnetExceptItself() throws {
        let subnet = Subnet(own: try #require(IPv4("192.168.1.200")), router: IPv4("192.168.1.1"), prefixLength: 24)
        let addresses = subnet.sweepAddresses()
        #expect(addresses.count == 253)
        #expect(!addresses.contains(try #require(IPv4("192.168.1.200"))))
        #expect(!addresses.contains(try #require(IPv4("192.168.1.0"))))
        #expect(!addresses.contains(try #require(IPv4("192.168.1.255"))))
        #expect(addresses.first == IPv4("192.168.1.1"))
    }

    @Test func aLargeSubnetIsSweptOnlyAroundThisMac() throws {
        let subnet = Subnet(own: try #require(IPv4("10.4.7.9")), router: IPv4("10.4.0.1"), prefixLength: 16)
        let addresses = subnet.sweepAddresses()
        #expect(addresses.count == 253)
        #expect(addresses.allSatisfy { $0.value >> 8 == 0x0A0407 })
    }

    @Test func aSmallSubnetIsSweptWithinItsOwnRange() throws {
        let subnet = Subnet(own: try #require(IPv4("192.168.1.66")), router: nil, prefixLength: 28)
        #expect(subnet.sweepAddresses().count == 13)  // .65 to .78, without .66
    }

    @Test func onlyAddressesOnTheSameNetworkAreLocal() throws {
        let subnet = Subnet(own: try #require(IPv4("10.4.7.9")), router: IPv4("10.4.0.1"), prefixLength: 16)
        #expect(subnet.contains(try #require(IPv4("10.4.200.3"))))
        #expect(!subnet.contains(try #require(IPv4("10.5.0.1"))))
        #expect(!subnet.contains(try #require(IPv4("8.8.8.8"))))
        #expect(!Subnet(own: try #require(IPv4("10.4.7.9")), router: nil, prefixLength: 0).contains(try #require(IPv4("8.8.8.8"))))
    }

    @Test func noUsableInterfaceMeansNoNetwork() {
        #expect(Subnet.choose(interfaces: [], routeInterface: nil, router: nil) == nil)
        let loopbackOnly = [Subnet.Interface(name: "lo0", address: localhost, prefixLength: 8)]
        #expect(Subnet.choose(interfaces: loopbackOnly, routeInterface: nil, router: nil) == nil)
    }

    @Test func thisMacsOtherAddressesOnTheSameNetworkAreKept() throws {
        // A Mac on Wi-Fi and on a wired dock is on the network twice.
        let interfaces = [
            Subnet.Interface(name: "en0", address: try #require(IPv4("192.168.86.164")), prefixLength: 24),
            Subnet.Interface(name: "en7", address: try #require(IPv4("192.168.86.178")), prefixLength: 24),
            Subnet.Interface(name: "en5", address: try #require(IPv4("10.0.0.5")), prefixLength: 24),
        ]
        let chosen = try #require(Subnet.choose(interfaces: interfaces, routeInterface: "en7", router: IPv4("192.168.86.1")))
        #expect(chosen.own == IPv4("192.168.86.178"))
        #expect(chosen.others == [try #require(IPv4("192.168.86.164"))])
    }

    @Test func theInterfaceWithTheDefaultRouteWins() throws {
        let interfaces = [
            Subnet.Interface(name: "en5", address: try #require(IPv4("10.0.0.5")), prefixLength: 24),
            Subnet.Interface(name: "en0", address: try #require(IPv4("192.168.1.200")), prefixLength: 24),
        ]
        let chosen = Subnet.choose(interfaces: interfaces, routeInterface: "en0", router: IPv4("192.168.1.1"))
        #expect(chosen == Subnet(own: try #require(IPv4("192.168.1.200")), router: IPv4("192.168.1.1"), prefixLength: 24))
    }
}

@Suite struct DescriptionAddressTests {
    private func reply(_ location: String) -> SSDPReply {
        SSDPReply(location: URL(string: location), server: nil, searchTarget: nil, usn: nil)
    }

    @Test func aDescriptionIsOnlyFetchedFromTheDeviceThatAnswered() throws {
        let sender = try #require(IPv4("192.168.1.1"))
        #expect(LiveUPnPClient.descriptionURL(reply("http://192.168.1.1:49152/desc.xml"), sender: sender) != nil)
        #expect(LiveUPnPClient.descriptionURL(reply("https://192.168.1.1/desc.xml"), sender: sender) != nil)
        #expect(LiveUPnPClient.descriptionURL(reply("http://192.168.1.9/desc.xml"), sender: sender) == nil)
        #expect(LiveUPnPClient.descriptionURL(reply("http://example.com/desc.xml"), sender: sender) == nil)
        #expect(LiveUPnPClient.descriptionURL(reply("file:///etc/passwd"), sender: sender) == nil)
    }

    @Test func aDescriptionSentAsAPartialReplyIsStillRead() throws {
        // The app asks for at most 64 KB. Some routers answer that with "206 Partial Content" and the whole file.
        let file = try Fixture.data("upnp/01-192.168.1.1-description.xml")
        let whole = LiveUPnPClient.description(in: HTTPReply(status: 200, headers: [:], body: file))
        let partial = LiveUPnPClient.description(in: HTTPReply(status: 206, headers: [:], body: file))
        #expect(whole?.deviceType == "urn:schemas-upnp-org:device:InternetGatewayDevice:2")
        #expect(partial == whole)
        #expect(LiveUPnPClient.description(in: HTTPReply(status: 404, headers: [:], body: file)) == nil)
        #expect(LiveUPnPClient.description(in: nil) == nil)
    }

    @Test func aDescriptionIsNotFetchedFromOutsideTheNetwork() throws {
        let home = Subnet(own: try #require(IPv4("192.168.1.200")), router: IPv4("192.168.1.1"), prefixLength: 24)
        let inside = try #require(IPv4("192.168.1.9"))
        let outside = try #require(IPv4("203.0.113.7"))
        #expect(LiveUPnPClient.descriptionURL(reply("http://192.168.1.9/desc.xml"), sender: inside, within: home) != nil)
        #expect(LiveUPnPClient.descriptionURL(reply("http://203.0.113.7/desc.xml"), sender: outside, within: home) == nil)
        #expect(LiveUPnPClient.replies(from: [(outside, reply("http://203.0.113.7/desc.xml")), (inside, reply("http://192.168.1.9/desc.xml"))], within: home).map(\.0) == [inside])
        #expect(LiveUPnPClient.replies(from: [(inside, reply("http://192.168.1.9/desc.xml"))], within: nil).isEmpty)
    }
}

@Suite struct ServiceAssemblerTests {
    @Test func oneAnnouncementBecomesOneService() throws {
        var assembler = ServiceAssembler()
        let sender = try #require(IPv4("192.168.1.217"))
        let outcome = assembler.absorb(DNSMessage.records(in: Data(appleTV)), from: sender)
        #expect(outcome.records == [
            ServiceRecord(name: "Family Room", type: "_airplay._tcp", host: "Family-Room.local", addresses: [sender],
                          port: 7000, text: ["model": "AppleTV14,1", "osvers": "27.2.1", "flag": "", "k": "fffe"])
        ])
        #expect(outcome.questions.isEmpty)
    }

    @Test func aNewServiceTypeIsAskedAboutOnce() throws {
        var assembler = ServiceAssembler()
        let sender = try #require(IPv4("192.168.1.217"))
        let listing = header(answers: 1) + record(name: labels("_services._dns-sd._udp.local"), type: 12, data: labels("_airplay._tcp.local"))
        let first = assembler.absorb(DNSMessage.records(in: Data(listing)), from: sender)
        #expect(first.questions == [ServiceAssembler.Question(name: "_airplay._tcp.local", type: DNSMessage.pointer)])
        #expect(assembler.absorb(DNSMessage.records(in: Data(listing)), from: sender).questions.isEmpty)
    }

    @Test func anInstanceIsNotShownUntilItsOwnAddressIsKnown() throws {
        var assembler = ServiceAssembler()
        let sender = try #require(IPv4("192.168.1.45"))
        let instance = "Oven._homeconnect._tcp.local"
        let bare = header(answers: 1) + record(name: labels("_homeconnect._tcp.local"), type: 12, data: labels(instance))
        let first = assembler.absorb(DNSMessage.records(in: Data(bare)), from: sender)
        #expect(first.records.isEmpty)
        #expect(Set(first.questions) == [
            ServiceAssembler.Question(name: instance, type: DNSMessage.service),
            ServiceAssembler.Question(name: instance, type: DNSMessage.text),
        ])

        let located = header(answers: 1) + record(name: labels(instance), type: 33, data: [0, 0, 0, 0, 0, 80] + labels("oven.local"))
        let second = assembler.absorb(DNSMessage.records(in: Data(located)), from: sender)
        #expect(second.records.isEmpty)
        #expect(second.questions.contains(ServiceAssembler.Question(name: "oven.local", type: DNSMessage.address)))

        let addressed = header(answers: 1) + record(name: labels("oven.local"), type: 1, data: [192, 168, 1, 45])
        let third = assembler.absorb(DNSMessage.records(in: Data(addressed)), from: sender)
        #expect(third.records == [
            ServiceRecord(name: "Oven", type: "_homeconnect._tcp", host: "oven.local", addresses: [sender], port: 80, text: [:])
        ])
    }

    @Test func aDeviceAnsweringForASleepingOneDoesNotTakeOnItsServices() throws {
        var assembler = ServiceAssembler()
        let proxy = try #require(IPv4("192.168.1.217"))
        let instance = "Office Mac._smb._tcp.local"
        let message = header(answers: 3)
            + record(name: labels("_smb._tcp.local"), type: 12, data: labels(instance))
            + record(name: labels(instance), type: 33, data: [0, 0, 0, 0, 1, 189] + labels("office-mac.local"))
            + record(name: labels("office-mac.local"), type: 1, data: [192, 168, 1, 60])
        let outcome = assembler.absorb(DNSMessage.records(in: Data(message)), from: proxy)
        #expect(outcome.records.map(\.addresses) == [[try #require(IPv4("192.168.1.60"))]])
    }

    @Test func deviceInformationFollowsTheServiceWithTheSameName() throws {
        var assembler = ServiceAssembler()
        let sender = try #require(IPv4("192.168.1.217"))
        let details = record(name: labels("Family Room._device-info._tcp.local"), type: 16, data: strings([Array("model=J255AP".utf8)]))
        let message = Array(appleTV.dropFirst(12))
        let outcome = assembler.absorb(DNSMessage.records(in: Data(header(answers: 5) + message + details)), from: sender)
        let information = try #require(outcome.records.first { $0.type == "_device-info._tcp" })
        #expect(information.host == "Family-Room.local")
        #expect(information.addresses == [sender])
        #expect(information.text == ["model": "J255AP"])
    }

    @Test func theRealCaptureAssemblesIntoServices() throws {
        var assembler = ServiceAssembler()
        var latest: [String: ServiceRecord] = [:]
        for path in try Fixture.files(in: "bonjour") {
            // File names look like "bonjour/007-192.168.1.45.hex".
            let sender = try #require(IPv4(String(path.dropLast(4).split(separator: "-").last ?? "")))
            for record in assembler.absorb(DNSMessage.records(in: try Fixture.data(path)), from: sender).records {
                latest["\(record.name)|\(record.type)"] = record
            }
        }
        #expect(latest.count >= 10)
        #expect(latest.values.allSatisfy { !$0.addresses.isEmpty })
        #expect(latest.values.contains { $0.type == "_airplay._tcp" && $0.text["model"] != nil })
    }
}

@Suite(.serialized) struct LoopbackTests {
    @Test func reportsAListeningPortAndNotAClosedOne() async {
        let server = TestTCPServer { _ in }
        let closed = ClosedPort()
        let open = await LivePortChecker().openPorts(on: localhost, among: [closed.port, server.port], timeout: .milliseconds(500))
        #expect(open == [server.port])
    }

    @Test func readsAFrontPage() async {
        let server = TestTCPServer { client in
            _ = TestTCPServer.readRequest(client)
            TestTCPServer.write(client, "HTTP/1.1 200 OK\r\nServer: test/1.0\r\nConnection: close\r\n\r\n<html><title>Front page</title></html>")
        }
        let head = await LiveWebReader().head(of: localhost, port: server.port, secure: false)
        #expect(head == WebHead(status: 200, server: "test/1.0", title: "Front page", redirect: nil))
    }

    @Test func doesNotFollowARedirect() async {
        let server = TestTCPServer { client in
            _ = TestTCPServer.readRequest(client)
            TestTCPServer.write(client, "HTTP/1.1 302 Found\r\nLocation: /elsewhere\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        }
        let head = await LiveWebReader().head(of: localhost, port: server.port, secure: false)
        #expect(head?.status == 302)
        #expect(head?.redirect == "/elsewhere")
        #expect(server.connections == 1)
    }

    @Test(.timeLimit(.minutes(1))) func stopsReadingAnEndlessPage() async {
        let server = TestTCPServer { client in
            _ = TestTCPServer.readRequest(client)
            TestTCPServer.write(client, "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n<title>Endless</title>")
            let filler = String(repeating: "x", count: 4096)
            while TestTCPServer.write(client, filler) {}
        }
        let head = await LiveWebReader().head(of: localhost, port: server.port, secure: false)
        #expect(head?.title == "Endless")
    }

    @Test(.timeLimit(.minutes(1))) func givesUpOnAServerThatNeverAnswers() async {
        let server = TestTCPServer { _ in Thread.sleep(forTimeInterval: 8) }
        let started = ContinuousClock.now
        let head = await LiveWebReader().head(of: localhost, port: server.port, secure: false)
        #expect(head == nil)
        #expect(ContinuousClock.now - started < .seconds(4.5))
    }

    @Test func readsAGreetingWithoutSendingAnything() async {
        let heard = HeardBytes()
        let server = TestTCPServer { client in
            TestTCPServer.write(client, "SSH-2.0-Test_1.0\r\n")
            var buffer = [UInt8](repeating: 0, count: 64)
            var waiting = pollfd(fd: client, events: Int16(POLLIN), revents: 0)
            if poll(&waiting, 1, 600) > 0 { heard.add(max(0, recv(client, &buffer, buffer.count, 0))) }
            heard.finish()
        }
        let greeting = await LiveGreetingReader().greeting(from: localhost, port: server.port)
        #expect(greeting == "SSH-2.0-Test_1.0")
        #expect(await heard.total() == 0)
    }

    @Test func aPingToThisMacIsAnswered() async {
        let reply = await LivePinger().ping(localhost, timeout: .seconds(1))
        #expect(reply != nil)
    }

    @Test(.timeLimit(.minutes(1))) func aPingToNowhereGivesUpInTime() async {
        let started = ContinuousClock.now
        let reply = await LivePinger().ping(IPv4("192.0.2.1")!, timeout: .milliseconds(400))
        #expect(reply == nil)
        #expect(ContinuousClock.now - started < .seconds(2))
    }

    @Test func asksOnlyTheRouterForAName() async throws {
        let responder = TestUDPResponder { question in
            // Echo the question back with one pointer answer.
            Array(question.prefix(2)) + [0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0] + Array(question.dropFirst(12))
                + record(name: [0xC0, 12], type: 12, data: labels("porch-cam.lan"))
        }
        let names = LiveRouterNames(port: responder.port)
        let name = await names.name(of: try #require(IPv4("192.168.1.85")), askingRouter: localhost)
        #expect(name == "porch-cam.lan")
        #expect(responder.received == 1)
    }

    @Test func aRouterThatDoesNotAnswerGivesNoName() async throws {
        let responder = TestUDPResponder { _ in nil }
        let name = await LiveRouterNames(port: responder.port).name(of: try #require(IPv4("192.168.1.85")), askingRouter: localhost)
        #expect(name == nil)
    }
}

/// Counts the bytes a test server heard from the code under test.
final class HeardBytes: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes = 0
    private var done = false

    func add(_ count: Int) { lock.withLock { bytes += count } }
    func finish() { lock.withLock { done = true } }

    func total() async -> Int {
        for _ in 0..<40 {
            if lock.withLock({ done }) { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return lock.withLock { bytes }
    }
}

@Suite struct PrivateAddressTests {
    @Test func homeRangesArePrivateAndPublicOnesAreNot() throws {
        for text in ["192.168.1.1", "10.4.7.9", "172.16.0.1", "172.31.255.254", "169.254.3.4", "127.0.0.1"] {
            #expect(try #require(IPv4(text)).isPrivate, "\(text)")
        }
        for text in ["8.8.8.8", "172.32.0.1", "192.169.1.1", "11.0.0.1"] {
            #expect(try !#require(IPv4(text)).isPrivate, "\(text)")
        }
    }
}

/// From the independent review: what one device may make the listener hold and ask.
@Suite struct ServiceAssemblerLimitTests {
    private let sender = ip(".9")

    private func service(_ name: String, host: String) -> [DNSRecord] {
        let instance = "\(name)._ipp._tcp.local"
        return [
            DNSRecord(name: "_ipp._tcp.local", type: DNSMessage.pointer, data: .pointer(instance)),
            DNSRecord(name: instance, type: DNSMessage.service, data: .service(host: host, port: 631)),
            DNSRecord(name: instance, type: DNSMessage.text, data: .text([:])),
        ]
    }

    private func address(_ host: String, _ last: Int) -> DNSRecord {
        DNSRecord(name: host, type: DNSMessage.address, data: .address(ip(".\(last)")))
    }

    @Test func aHostsLatestAddressRecordsReplaceItsEarlierOnes() {
        var assembler = ServiceAssembler()
        let first = assembler.absorb(service("Printer", host: "x.local") + [address("x.local", 50)], from: sender)
        #expect(first.records.map(\.addresses) == [[ip(".50")]])
        let second = assembler.absorb([address("x.local", 60)], from: sender)
        #expect(second.records.map(\.addresses) == [[ip(".60")]])
    }

    @Test func aHostWithTwoAddressesInOneMessageKeepsBoth() {
        var assembler = ServiceAssembler()
        let outcome = assembler.absorb(service("Mac", host: "mac.local") + [address("mac.local", 30), address("mac.local", 31)], from: sender)
        #expect(outcome.records.map(\.addresses) == [[ip(".30"), ip(".31")]])
    }

    @Test func oneMessageCannotGiveAHostMoreThanAFewAddresses() {
        var assembler = ServiceAssembler()
        let outcome = assembler.absorb(service("Printer", host: "x.local") + (1...254).map { address("x.local", $0) }, from: sender)
        #expect(outcome.records.count == 1)
        #expect((outcome.records.first?.addresses.count ?? 99) <= 4)
    }

    @Test func theNumberOfServiceTypesIsLimited() {
        var assembler = ServiceAssembler()
        var records: [DNSRecord] = []
        for index in 0..<3000 {
            records.append(DNSRecord(name: "X._t\(index)._tcp.local", type: DNSMessage.service, data: .service(host: "x.local", port: 1)))
            records.append(DNSRecord(name: "_u\(index)._udp.local", type: DNSMessage.pointer, data: .pointer("Y._u\(index)._udp.local")))
        }
        _ = assembler.absorb(records, from: sender)
        #expect(assembler.typeNames.count <= 200)
    }
}

/// From the check run on a real router: its answers to the two router questions take about five seconds.
@Suite struct SlowRouterTests {
    @Test(.timeLimit(.minutes(1))) func aQuestionCanBeGivenLongerThanAPageToAnswer() async throws {
        let server = TestTCPServer { client in
            _ = TestTCPServer.readRequest(client)
            Thread.sleep(forTimeInterval: 4)
            TestTCPServer.write(client, "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
        }
        let url = try #require(URL(string: "http://127.0.0.1:\(server.port)/upnp/control"))
        async let patient = LocalHTTP.request(url, method: "POST", body: Data("q".utf8), timeout: .seconds(8))
        async let usual = LocalHTTP.request(url, method: "POST", body: Data("q".utf8))
        #expect(await patient?.status == 200)
        #expect(await usual == nil)
    }

    @Test func readingThePortListStopsWhenTimeIsUp() async {
        let entry = Data("<NewExternalPort>8080</NewExternalPort><NewProtocol>TCP</NewProtocol><NewInternalPort>80</NewInternalPort><NewInternalClient>192.168.1.20</NewInternalClient>".utf8)
        let asked = CallLog<Int>()
        let none = await LiveRouterClient.entries(until: .now - .seconds(1)) { index in asked.add(index); return entry }
        #expect(none.isEmpty)
        #expect(asked.count == 0)

        let all = await LiveRouterClient.entries(until: .now + .seconds(60)) { index in asked.add(index); return entry }
        #expect(all.count == 64)
        #expect(asked.all == Array(0..<64))
    }
}

/// Keeps what a test server was sent.
private final class SentText: @unchecked Sendable {
    private let lock = NSLock()
    private var texts: [String] = []
    func add(_ text: String) { lock.withLock { texts.append(text) } }
    var last: String { lock.withLock { texts.last ?? "" } }
}

@Suite(.serialized) struct ModelServerTests {
    private let brief = DeviceBrief(Device(
        id: "ip:192.168.1.9", addresses: [IPv4("192.168.1.9")!], maker: "Samsung", kind: .television, deviceName: "Den TV",
        model: "QN65S90C", firstSeen: Date(timeIntervalSince1970: 1_780_000_000), lastSeen: Date(timeIntervalSince1970: 1_780_000_000)))

    private func address(_ port: Int) -> ModelServerAddress { ModelServerAddress("127.0.0.1:\(port)")! }

    private func answering(_ reply: String) -> TestTCPServer {
        TestTCPServer { client in
            _ = TestTCPServer.readRequestWithBody(client)
            TestTCPServer.write(client, reply)
        }
    }

    @Test func listsTheModelsAServerHas() async {
        let sent = SentText()
        let server = TestTCPServer { client in
            sent.add(TestTCPServer.readRequestWithBody(client))
            TestTCPServer.write(client, TestTCPServer.json(
                "200 OK", #"{"object":"list","data":[{"id":"small:1b"},{"id":"big:20b","object":"model"},{"object":"model"}]}"#))
        }
        #expect(await ModelServer.models(at: address(server.port)) == ["small:1b", "big:20b"])
        #expect(sent.last.hasPrefix("GET /v1/models HTTP/1.1"))
    }

    @Test func somethingThatIsNotAModelServerHasNoList() async {
        let closed = ClosedPort()
        #expect(await ModelServer.models(at: address(closed.port)) == nil)
        // Each server is kept in a constant: one that is let go stops listening, and the test would pass for the wrong reason.
        let failing = answering(TestTCPServer.json("500 Internal Server Error", "{}"))
        #expect(await ModelServer.models(at: address(failing.port)) == nil)
        let page = answering(TestTCPServer.json("200 OK", "<html>router</html>"))
        #expect(await ModelServer.models(at: address(page.port)) == nil)
        let other = answering(TestTCPServer.json("200 OK", #"{"models":[]}"#))
        #expect(await ModelServer.models(at: address(other.port)) == nil)
        let empty = answering(TestTCPServer.json("200 OK", #"{"data":[]}"#))
        #expect(await ModelServer.models(at: address(empty.port)) == [])
        #expect([failing, page, other, empty].map(\.connections) == [1, 1, 1, 1])
    }

    @Test func asksForADescriptionAndReadsTheAnswer() async throws {
        let sent = SentText()
        let content = "```json\n{\"sentences\": \"A Samsung television.\", \"kind\": \"television\", \"used\": [1, 2]}\n```"
        let reply = try String(decoding: JSONSerialization.data(withJSONObject: [
            "choices": [["index": 0, "message": ["role": "assistant", "content": content]]],
        ]), as: UTF8.self)
        let server = TestTCPServer { client in
            sent.add(TestTCPServer.readRequestWithBody(client))
            TestTCPServer.write(client, TestTCPServer.json("200 OK", reply))
        }
        let writer = ServerWriter(address: address(server.port), model: "small:1b")
        #expect(writer.id == "server:http://127.0.0.1:\(server.port)|small:1b")
        #expect(writer.label == "small:1b")
        #expect(try await writer.tell(brief) == RawTelling(sentences: "A Samsung television.", kind: "television", used: [1, 2]))

        let request = sent.last
        #expect(request.hasPrefix("POST /v1/chat/completions HTTP/1.1"))
        let head = request.components(separatedBy: "\r\n\r\n")[0].lowercased()
        #expect(head.contains("content-type: application/json"))
        #expect(!head.contains("authorization") && !head.contains("cookie"))
        let body = try #require(request.range(of: "\r\n\r\n").map { String(request[$0.upperBound...]) })
        let asked = try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        #expect(asked["model"] as? String == "small:1b")
        #expect(asked["temperature"] as? Double == 0)
        #expect(asked["stream"] as? Bool == false)
        let messages = try #require(asked["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["system", "user"])
        #expect(messages[0]["content"]?.contains(WriterPrompt.instructions) == true)
        #expect(messages[0]["content"]?.contains(WriterPrompt.answerShape) == true)
        #expect(messages[1]["content"] == WriterPrompt.question(brief))
    }

    @Test func aServerThatFailsThrowsInsteadOfMakingSomethingUp() async {
        func tell(_ port: Int) async throws -> RawTelling { try await ServerWriter(address: address(port), model: "m").tell(brief) }
        let prose = #"{"choices":[{"message":{"role":"assistant","content":"It is a television, I think."}}]}"#
        let replies = [
            TestTCPServer.json("500 Internal Server Error", #"{"error":"model not loaded"}"#),
            TestTCPServer.json("200 OK", "not json at all"),
            TestTCPServer.json("200 OK", #"{"choices":[]}"#),
            TestTCPServer.json("200 OK", #"{"choices":[{"message":{"role":"assistant","content":null}}]}"#),
            TestTCPServer.json("200 OK", prose),
        ]
        for reply in replies {
            let server = answering(reply)
            await #expect(throws: (any Error).self, "\(reply.prefix(40))") { try await tell(server.port) }
            #expect(server.connections == 1, "\(reply.prefix(40))")
        }
        let closed = ClosedPort()
        await #expect(throws: (any Error).self) { try await tell(closed.port) }
    }

    @Test func aRedirectToSomewhereElseIsNotFollowed() async {
        let elsewhere = answering(TestTCPServer.json("200 OK", #"{"choices":[{"message":{"content":"{\"sentences\":\"Followed.\"}"}}]}"#))
        let server = answering(TestTCPServer.json(
            "307 Temporary Redirect", "", extra: "Location: http://127.0.0.1:\(elsewhere.port)/v1/chat/completions\r\n"))
        await #expect(throws: (any Error).self) {
            try await ServerWriter(address: address(server.port), model: "m").tell(brief)
        }
        #expect(elsewhere.connections == 0)
        #expect(server.connections == 1)
        #expect(await ModelServer.models(at: address(server.port)) == nil)
    }
}
