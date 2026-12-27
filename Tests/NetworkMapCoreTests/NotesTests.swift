import Foundation
import Testing
@testable import NetworkMapCore

private let moment = Date(timeIntervalSince1970: 1_800_000_000)

private func device(
    _ last: String, name: String? = nil, kind: DeviceKind = .unknown, reply: Double? = 12, evidence: [Evidence] = [], maker: String? = nil
) -> Device {
    Device(
        id: "ip:192.168.1" + last, addresses: [ip(last)], evidence: evidence, maker: maker, kind: kind, deviceName: name,
        firstSeen: moment, lastSeen: moment, lastReplyMs: reply)
}

@Suite struct NotesTests {
    private func notes(
        _ devices: [Device], router: RouterReport? = nil, thisMac: Set<IPv4> = [], new: Set<String> = [], closely: Bool = true
    ) -> [Note] {
        Notes.notes(for: devices, router: router, thisMac: thisMac, new: new, lookedClosely: closely)
    }

    private func note(_ topic: Note.Topic, in notes: [Note]) -> Note? { notes.first { $0.topic == topic } }

    @Test func aQuietWellNamedNetworkHasNothingToSay() {
        #expect(notes([device(".20", name: "Den TV", kind: .television), device(".21", name: "Porch cam", kind: .camera)]) == [])
    }

    @Test func portsTheRouterOpenedAreNamedWithTheDeviceBehindThem() {
        let devices = [device(".20", name: "Den box", kind: .storage)]
        let report = RouterReport(connected: true, mappings: [
            PortMapping(externalPort: 32400, internalPort: 32400, internalClient: ip(".20"), proto: "tcp", description: "media"),
            PortMapping(externalPort: 51413, internalPort: 51413, internalClient: ip(".99"), proto: "UDP", description: ""),
        ])
        let found = note(.routerPorts, in: notes(devices, router: report))
        #expect(found?.title == "2 ports are open to the internet")
        #expect(found?.detail.contains("32400 (TCP) to Den box") == true)
        #expect(found?.detail.contains("51413 (UDP) to 192.168.1.99") == true)
        #expect(found?.devices == ["ip:192.168.1.20"])
        // It comes first: it is the one note about the outside world.
        #expect(notes(devices + [device(".30")], router: report).first?.topic == .routerPorts)
    }

    // MARK: At a glance: what a card shows before any sentence is read

    @Test func openPortsAreCountedAndTaggedOnTheDeviceBehindThem() {
        let devices = [device(".20", name: "Den box", kind: .storage)]
        let report = RouterReport(connected: true, mappings: [
            PortMapping(externalPort: 32400, internalPort: 32400, internalClient: ip(".20"), proto: "tcp", description: "media"),
            PortMapping(externalPort: 32401, internalPort: 32401, internalClient: ip(".20"), proto: "tcp", description: ""),
            PortMapping(externalPort: 51413, internalPort: 51413, internalClient: ip(".99"), proto: "UDP", description: ""),
        ])
        let found = note(.routerPorts, in: notes(devices, router: report))
        #expect(found?.count == 3)
        #expect(found?.caption == "ports open to the internet")
        #expect(found?.tags == ["ip:192.168.1.20": "32400, 32401"])
        // A port that leads to no device the app knows is still shown, as a stranger with its address.
        #expect(found?.extras == [Note.Extra(label: "192.168.1.99", tag: "51413")])
        #expect(found?.allClear == false)
    }

    @Test func noOpenPortsIsGoodNews() {
        let found = notes([device(".30")], router: RouterReport(connected: true, mappings: [])).last
        #expect(found?.allClear == true)
        #expect(found?.count == 0)
        #expect(found?.caption == "No ports open to the internet")
    }

    @Test func whatThisMacSharesIsListedByName() {
        let mac = device(".10", name: "Den Mac", kind: .laptop, evidence: [
            Evidence(source: .bonjour, key: "type", value: "_smb._tcp"), Evidence(source: .bonjour, key: "type", value: "_ssh._tcp"),
        ])
        let found = note(.thisMac, in: notes([mac], thisMac: [ip(".10")]))
        #expect(found?.count == 2)
        #expect(found?.caption == "shared from this Mac")
        // What it shares hangs under the Mac itself, one to a line.
        #expect(found?.tags == ["ip:192.168.1.10": "File Sharing\nRemote Login"])
        #expect(found?.extras == [])
    }

    @Test func slowDevicesCarryHowLongTheyTook() {
        var devices = (20..<28).map { device(".\($0)", name: "Thing \($0)", kind: .plug, reply: 10) }
        devices.append(device(".40", name: "Porch cam", kind: .camera, reply: 310))
        let found = note(.slow, in: notes(devices))
        #expect(found?.count == 1)
        #expect(found?.caption == "slow to answer")
        #expect(found?.tags == ["ip:192.168.1.40": "310 ms"])
    }

    @Test func devicesBackAfterDaysAwayAreWorthALook() {
        let guest = device(".60", name: "Guest phone"), tv = device(".61", name: "Family room TV")
        let found = Notes.notes(
            for: [guest, tv], router: nil, thisMac: [], new: [], lookedClosely: true, back: [guest.id: 3 * 86_400]
        ).first { $0.topic == .back }
        #expect(found?.devices == [guest.id])
        #expect(found?.count == 1 && found?.caption == "back after a while")
        #expect(found?.tags == [guest.id: "3 days"])
        #expect(found?.title == "Guest phone is back after 3 days away.")
        // A device that is back but no longer on the list is not counted.
        #expect(Notes.notes(for: [tv], router: nil, thisMac: [], new: [], lookedClosely: true, back: ["gone": 86_400])
            .contains { $0.topic == .back } == false)
    }

    @Test func theOtherNotesCountTheirDevices() {
        let page = Evidence(source: .web, key: "title", value: "Admin")
        let devices = [
            device(".20"), device(".21"), device(".22", name: "Den TV", kind: .television, reply: nil),
            device(".23", name: "Hub", kind: .hub, evidence: [page]),
        ]
        let all = notes(devices, new: ["ip:192.168.1.23"])
        #expect(note(.silent, in: all)?.count == 2)
        #expect(note(.silent, in: all)?.caption == "say nothing about themselves")
        #expect(note(.notAnswering, in: all)?.count == 1)
        #expect(note(.notAnswering, in: all)?.caption == "not answering")
        #expect(note(.webPages, in: all)?.count == 1)
        #expect(note(.webPages, in: all)?.caption == "has a web page")
        #expect(note(.arrivals, in: all)?.count == 1)
        #expect(note(.arrivals, in: all)?.caption == "new since last time")
        #expect(note(.silent, in: notes([device(".20")]))?.caption == "says nothing about itself")
    }

    // MARK: One short line: what an opened finding says before its devices

    @Test func everyFindingSaysWhatItMeansInOneShortLine() {
        let page = Evidence(source: .web, key: "title", value: "Admin")
        let sharing = Evidence(source: .bonjour, key: "type", value: "_smb._tcp")
        let devices = [
            device(".20"), device(".22", name: "Den TV", kind: .television, reply: nil),
            device(".23", name: "Hub", kind: .hub, evidence: [page]), device(".24", name: "Porch cam", kind: .camera, reply: 900),
            device(".25", name: "Guest phone", kind: .phone), device(".200", name: "Den Mac", kind: .laptop, evidence: [sharing]),
        ]
        let report = RouterReport(connected: true, mappings: [
            PortMapping(externalPort: 32400, internalPort: 32400, internalClient: ip(".23"), proto: "tcp", description: ""),
        ])
        let all = Notes.notes(
            for: devices, router: report, thisMac: [ip(".200")], new: ["ip:192.168.1.24"], lookedClosely: true,
            back: ["ip:192.168.1.25": 3 * 86_400])
        #expect(Set(all.map(\.topic)) == [.routerPorts, .thisMac, .webPages, .arrivals, .back, .notAnswering, .slow, .silent])
        for found in all {
            #expect(!found.hint.isEmpty && found.hint.count <= 56, "\(found.topic)")
            // It names no device: the devices are listed under it.
            #expect(!found.hint.contains("Den") && !found.hint.contains("192.168"), "\(found.topic)")
        }
        #expect(note(.routerPorts, in: all)?.hint == "The router lets this in from outside.")
        #expect(note(.thisMac, in: all)?.hint == "Anything on this network can reach it.")
        #expect(note(.webPages, in: all)?.hint == "Anyone on this network can open it.")
        #expect(note(.arrivals, in: all)?.hint == "Not here the last time the app looked.")
        #expect(note(.back, in: all)?.hint == "Gone a day or more, and answering again.")
        #expect(note(.notAnswering, in: all)?.hint == "Was here before and is quiet now.")
        #expect(note(.slow, in: all)?.hint == "Takes a long time to answer.")
        #expect(note(.silent, in: all)?.hint == "Holds an address and announces nothing.")
        let none = Notes.notes(
            for: [device(".30", name: "Den TV", kind: .television)], router: RouterReport(connected: true, mappings: []), thisMac: [],
            new: [], lookedClosely: true)
        #expect(none.last?.hint == "The router reports none.")
        // Several of a kind are spoken of as several.
        let page2 = Evidence(source: .web, key: "title", value: "Admin")
        let more = notes([
            device(".20"), device(".21"), device(".22", name: "Den TV", kind: .television, reply: nil),
            device(".26", name: "Den lamp", kind: .bulb, reply: nil), device(".23", name: "Hub", kind: .hub, evidence: [page2]),
            device(".27", name: "Plug", kind: .plug, evidence: [page2]),
        ])
        #expect(note(.silent, in: more)?.hint == "Hold an address and announce nothing.")
        #expect(note(.notAnswering, in: more)?.hint == "Were here before and are quiet now.")
        #expect(note(.webPages, in: more)?.hint == "Anyone on this network can open them.")
    }

    @Test func aRouterThatReportsNothingOpenSaysSoLast() {
        let all = notes([device(".30")], router: RouterReport(connected: true, mappings: []))
        #expect(all.last?.topic == .routerPorts)
        #expect(all.last?.title == "No ports are open to the internet")
        // No answer from the router is not "none open".
        #expect(note(.routerPorts, in: notes([device(".30")], router: nil)) == nil)
    }

    @Test func whatThisMacOffersTheNetworkIsNamed() {
        func mac(_ types: [String]) -> Device {
            device(".200", name: "Den Mac", kind: .laptop, evidence: types.map { Evidence(source: .bonjour, key: "type", value: $0) }, maker: "Apple")
        }
        let found = note(.thisMac, in: notes([mac(["_smb._tcp", "_ssh._tcp", "_sftp-ssh._tcp", "_airplay._tcp"])], thisMac: [ip(".200")]))
        #expect(found?.title == "This Mac is offering File Sharing and Remote Login to the network")
        #expect(found?.detail.contains("System Settings") == true)
        #expect(found?.devices == ["ip:192.168.1.200"])
        // AirPlay alone is how Macs come, and another Mac's sharing is its owner's business.
        #expect(note(.thisMac, in: notes([mac(["_airplay._tcp"])], thisMac: [ip(".200")])) == nil)
        #expect(note(.thisMac, in: notes([mac(["_smb._tcp"])], thisMac: [ip(".201")])) == nil)
    }

    @Test func devicesWithAWebPageAreCountedWithoutClaimingTheyAreOpen() {
        let page = [Evidence(source: .web, key: "title", value: "Welcome")]
        let found = note(.webPages, in: notes([
            device(".20", name: "Den box", evidence: page), device(".21", name: "Porch cam", kind: .camera, evidence: page),
            device(".22", name: "Hall TV", kind: .television),
            // A device that only gives a server's name when asked has no page to open.
            device(".23", name: "Den speaker", kind: .speaker, evidence: [Evidence(source: .web, key: "server", value: "httpd")]),
        ]))
        #expect(found?.title == "2 devices have a web page of their own")
        #expect(found?.detail.contains("Den box and Porch cam") == true)
        #expect(found?.detail.lowercased().contains("no login") == false)
        #expect(found?.devices.count == 2)
    }

    @Test func newArrivalsAreNamed() {
        let devices = [device(".20", name: "Den TV", kind: .television), device(".21", name: "Guest phone", kind: .phone)]
        let found = note(.arrivals, in: notes(devices, new: ["ip:192.168.1.21"]))
        #expect(found?.title == "1 device is new since last time")
        #expect(found?.detail.contains("Guest phone") == true)
    }

    @Test func devicesThatStoppedAnsweringAreOnlyReportedAfterACloseLook() {
        let devices = [device(".20", name: "Den TV", kind: .television, reply: nil), device(".21", name: "Porch cam", kind: .camera)]
        #expect(note(.notAnswering, in: notes(devices))?.title == "1 device is not answering")
        // When only listening the app has not asked, so silence means nothing.
        #expect(note(.notAnswering, in: notes(devices, closely: false)) == nil)
    }

    @Test func aDeviceMuchSlowerThanTheRestIsReported() {
        var devices = (20..<28).map { device(".\($0)", name: "Thing \($0)", kind: .plug, reply: 10) }
        devices.append(device(".40", name: "Porch cam", kind: .camera, reply: 310))
        devices.append(device(".41", name: "Hall plug", kind: .plug, reply: 60))
        let found = note(.slow, in: notes(devices))
        #expect(found?.title == "1 device answers slowly")
        #expect(found?.detail.contains("Porch cam (310 ms)") == true)
        #expect(found?.devices == ["ip:192.168.1.40"])
        // Where everything is slow, nothing is the odd one out.
        let allSlow = (20..<26).map { device(".\($0)", name: "Thing \($0)", kind: .plug, reply: 400) }
        #expect(note(.slow, in: notes(allSlow)) == nil)
    }

    @Test func devicesThatSayNothingAreCounted() {
        let found = note(.silent, in: notes([
            device(".20"), device(".21"), device(".22", name: "living"), device(".23", name: "Den TV", kind: .television),
        ]))
        #expect(found?.title == "2 devices say nothing about themselves")
        #expect(found?.devices == ["ip:192.168.1.20", "ip:192.168.1.21"])
    }

    @Test func whatAnApprovedReadCameToIsSaidInASentence() {
        #expect(Notes.makersSentence(gained: nil).hasPrefix("Nothing was read."))
        #expect(Notes.makersSentence(gained: 0) == "The addresses were read, and they named no maker the app did not already have.")
        #expect(Notes.makersSentence(gained: 1) == "Found who made 1 device.")
        #expect(Notes.makersSentence(gained: 17) == "Found who made 17 devices.")
    }

    @Test func theDevicesOfANoteCanBeToldApart() {
        let devices = [
            device(".5", name: "Mesh node", kind: .router), device(".6", name: "Mesh node", kind: .router),
            device(".7", name: "Porch cam", kind: .camera), device(".30"), device(".31"),
        ]
        let labels = Notes.labels(for: devices.map(\.id) + ["gone"], in: devices)
        // A name that is the only one of its kind stands alone; a shared one carries the end of its address;
        // a device with no name of its own goes by its address.
        #expect(labels.map(\.label) == ["Mesh node · .5", "Mesh node · .6", "Porch cam", "192.168.1.30", "192.168.1.31"])
        #expect(labels.map(\.id) == devices.map(\.id))
        // A name shared with a device outside the note is still not enough to tell which one is meant.
        #expect(Notes.labels(for: [devices[0].id, devices[2].id], in: devices).map(\.label) == ["Mesh node · .5", "Porch cam"])
    }

    @Test func aDeviceWithNoNameButAKnownKindGoesByWhatItIs() {
        let devices = [
            device(".40", kind: .television, maker: "Soylent"), device(".41", kind: .camera), device(".42", kind: .camera),
            device(".43"), device(".44", maker: "Acme"),
        ]
        // "Soylent television" says more than an address. Two cameras carry the end of theirs.
        // One the app knows nothing about, or only the maker of, still goes by its address.
        #expect(Notes.labels(for: devices.map(\.id), in: devices).map(\.label)
            == ["Soylent television", "Camera · .41", "Camera · .42", "192.168.1.43", "192.168.1.44"])
    }

    @Test func longListsOfNamesAreCutShort() {
        let devices = (20..<26).map { device(".\($0)", name: "Thing \($0)", kind: .plug, reply: nil) }
        let detail = note(.notAnswering, in: notes(devices))?.detail ?? ""
        #expect(detail.contains("Thing 20, Thing 21, Thing 22 and 3 more"))
    }
}
