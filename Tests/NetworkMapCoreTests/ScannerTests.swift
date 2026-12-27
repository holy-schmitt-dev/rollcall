import Foundation
import Testing
@testable import NetworkMapCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let wyze = HardwareAddress("d0:3f:27:00:00:01")!
private let other = HardwareAddress("7c:78:b2:00:00:02")!
private let registry = MakerRegistry(makers: "d0:3f:27\tWyze Labs Inc\n", names: "wyze labs\tWyze\n")

@Suite struct DeviceMergerTests {
    @Test func oneHardwareAddressWithTwoAddressesIsOneDevice() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.neighbour(NeighbourEntry(address: ip(".50"), hardwareAddress: wyze)), at: start)
        merger.merge(.neighbour(NeighbourEntry(address: ip(".51"), hardwareAddress: wyze)), at: start)
        #expect(merger.devices.map(\.id) == ["d0:3f:27:00:00:01"])
        #expect(merger.devices.first?.addresses == [ip(".50"), ip(".51")])
        #expect(merger.devices.first?.maker == "Wyze")
    }

    @Test func thisMacOnWiFiAndCableAtOnceIsOneDevice() {
        var merger = DeviceMerger(registry: registry)
        merger.ownAddresses = [ip(".164"), ip(".178")]
        merger.merge(.service(announcement("Den Mac", host: "den-mac.local", at: [ip(".164")]), addresses: [ip(".164")]), at: start)
        merger.merge(.ping(ip(".178"), milliseconds: 3), at: start + 1)
        merger.merge(.routerName(ip(".178"), "dens-mbp.lan"), at: start + 2)
        #expect(merger.devices.count == 1)
        #expect(merger.devices.first?.addresses == [ip(".164"), ip(".178")])
        #expect(merger.devices.first?.deviceName == "Den Mac")
        // In the other order too, and nothing else is drawn in.
        var late = DeviceMerger(registry: registry)
        late.ownAddresses = [ip(".164"), ip(".178")]
        late.merge(.ping(ip(".178"), milliseconds: 3), at: start)
        late.merge(.service(announcement("Den Mac", host: "den-mac.local", at: [ip(".164")]), addresses: [ip(".164")]), at: start + 1)
        #expect(late.devices.count == 1)
        late.merge(.ping(ip(".50"), milliseconds: 9), at: start + 2)
        #expect(late.devices.count == 2)
    }

    @Test func thisMacsTwoHardwareAddressesAreStillOneMachine() {
        // Wi-Fi and cable each have a hardware address of their own. Once those can be read, the second
        // must not be taken for another device moving in.
        var merger = DeviceMerger(registry: registry)
        merger.ownAddresses = [ip(".164"), ip(".178")]
        merger.merge(.service(announcement("Den Mac", host: "den-mac.local", at: [ip(".164")]), addresses: [ip(".164")]), at: start)
        for pass in 0..<2 {
            merger.merge(.neighbour(NeighbourEntry(address: ip(".164"), hardwareAddress: wyze)), at: start + Double(pass * 10 + 1))
            merger.merge(.neighbour(NeighbourEntry(address: ip(".178"), hardwareAddress: other)), at: start + Double(pass * 10 + 2))
            #expect(merger.devices.count == 1, "pass \(pass)")
            #expect(merger.devices.first?.addresses == [ip(".164"), ip(".178")], "pass \(pass)")
            #expect(merger.devices.first?.deviceName == "Den Mac")
            // It keeps the first one it was known by, so it is the same entry from one pass to the next.
            #expect(merger.devices.first?.hardwareAddress == wyze, "pass \(pass)")
        }
    }

    @Test func aBonjourDeviceThenItsHardwareAddressIsStillOneDevice() {
        var merger = DeviceMerger(registry: registry)
        let record = announcement("Family Room", host: "tv.local", at: [ip(".50")], text: ["model": "AppleTV14,1"])
        merger.merge(.service(record, addresses: [ip(".50")]), at: start)
        merger.merge(.neighbour(NeighbourEntry(address: ip(".50"), hardwareAddress: other)), at: start + 10)
        #expect(merger.devices.count == 1)
        let device = merger.devices[0]
        #expect(device.id == "7c:78:b2:00:00:02")
        #expect(device.evidence.contains(Evidence(source: .bonjour, key: "text.model", value: "AppleTV14,1")))
        #expect(device.kind == .setTopBox)
        #expect(device.deviceName == "Family Room")
        #expect(device.firstSeen == start)
    }

    @Test func anAddressChangeKeepsTheDeviceAndWhenItWasFirstSeen() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.service(announcement("TV", host: "tv.local", at: [ip(".50")]), addresses: [ip(".50")]), at: start)
        merger.merge(.service(announcement("TV", host: "tv.local", at: [ip(".60")]), addresses: [ip(".60")]), at: start + 100)
        #expect(merger.devices.count == 1)
        #expect(merger.devices[0].addresses == [ip(".60")])
        #expect(merger.devices[0].firstSeen == start)
        #expect(merger.devices[0].lastSeen == start + 100)
        #expect(merger.device(at: ip(".50")) == nil)
    }

    @Test func theOwnersBrandOutranksTheAppsReading() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.neighbour(NeighbourEntry(address: ip(".50"), hardwareAddress: wyze)), at: start)
        #expect(merger.devices[0].maker == "Wyze")
        merger.rename("d0:3f:27:00:00:01", to: nil, kind: nil, maker: "reolink")
        #expect(merger.devices[0].userMaker == "reolink")
        #expect(merger.devices[0].maker == "Reolink")
        // It holds as more is learned about the device.
        merger.merge(.routerName(ip(".50"), "closet.lan"), at: start + 5)
        #expect(merger.devices[0].maker == "Reolink")
        // Taking the brand away gives the app's reading back.
        merger.rename("d0:3f:27:00:00:01", to: nil, kind: nil, maker: nil)
        #expect(merger.devices[0].maker == "Wyze")
    }

    @Test func aBrandTheOwnerGivesSaysWhatASilentDeviceProbablyIs() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.ping(ip(".60"), milliseconds: 4), at: start)
        merger.rename("ip:192.168.1.60", to: nil, kind: nil, maker: "nintendo")
        let device = merger.devices[0]
        #expect(device.maker == "Nintendo")
        #expect(device.kind == .console && device.kindIsGuess)
    }

    @Test func aRememberedBrandComesBackWithTheDevice() {
        let remembered = Device(
            id: "d0:3f:27:00:00:01", hardwareAddress: wyze, addresses: [ip(".50")], maker: "Wyze", userMaker: "Reolink",
            firstSeen: start - 864_000, lastSeen: start - 600)
        var merger = DeviceMerger(registry: registry)
        merger.merge(.remembered(remembered), at: start)
        #expect(merger.devices[0].maker == "Reolink")
        // The same when the device was seen before its saved record was read.
        var live = DeviceMerger(registry: registry)
        live.merge(.neighbour(NeighbourEntry(address: ip(".50"), hardwareAddress: wyze)), at: start)
        live.merge(.remembered(remembered), at: start + 1)
        #expect(live.devices.count == 1)
        #expect(live.devices[0].userMaker == "Reolink" && live.devices[0].maker == "Reolink")
    }

    @Test func aDeviceIsRekeyedAsMoreIsLearnedAndKeepsWhatTheUserCalledIt() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.ping(ip(".50"), milliseconds: 4), at: start)
        #expect(merger.devices.map(\.id) == ["ip:192.168.1.50"])
        merger.rename("ip:192.168.1.50", to: "Porch", kind: .camera, maker: nil)

        merger.merge(.service(announcement("Cam", host: "Cam.local", at: [ip(".50")]), addresses: [ip(".50")]), at: start + 5)
        #expect(merger.devices.map(\.id) == ["host:cam.local"])
        #expect(merger.devices[0].userName == "Porch")

        merger.merge(.ports(ip(".50"), [443, 80]), at: start + 6)
        merger.merge(.routerName(ip(".50"), "porch.lan"), at: start + 7)
        merger.merge(.neighbour(NeighbourEntry(address: ip(".50"), hardwareAddress: wyze)), at: start + 8)
        #expect(merger.devices.count == 1)
        let device = merger.devices[0]
        #expect(device.id == "d0:3f:27:00:00:01")
        #expect(device.userName == "Porch")
        #expect(device.userKind == .camera)
        #expect(device.firstSeen == start)
        #expect(device.openPorts == [80, 443])
        #expect(device.evidence.contains(Evidence(source: .bonjour, key: "host", value: "Cam.local")))
        #expect(device.evidence.contains(Evidence(source: .routerName, key: "name", value: "porch.lan")))
    }

    @Test func aDifferentHardwareAddressAtTheSameAddressIsADifferentDevice() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.neighbour(NeighbourEntry(address: ip(".50"), hardwareAddress: wyze)), at: start)
        merger.merge(.neighbour(NeighbourEntry(address: ip(".50"), hardwareAddress: other)), at: start + 1)
        #expect(merger.devices.count == 2)
        #expect(merger.device(at: ip(".50"))?.id == "7c:78:b2:00:00:02")
    }

    @Test func silenceFromAnUnknownAddressIsNotADevice() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.ping(ip(".9"), milliseconds: nil), at: start)
        merger.merge(.routerName(ip(".9"), "ghost.lan"), at: start)
        merger.merge(.ports(ip(".9"), [80]), at: start)
        #expect(merger.devices.isEmpty)
    }

    @Test func aMissedPingMarksADeviceAsNotAnsweringWithoutForgettingIt() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.ping(ip(".9"), milliseconds: 4), at: start)
        merger.merge(.ping(ip(".9"), milliseconds: nil), at: start + 45)
        #expect(merger.devices.count == 1)
        #expect(merger.devices[0].lastReplyMs == nil)
        #expect(merger.devices[0].lastSeen == start)
    }

    @Test func checkingPortsAgainReplacesTheOldAnswer() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.ping(ip(".9"), milliseconds: 4), at: start)
        merger.merge(.ports(ip(".9"), [80, 62078]), at: start)
        merger.merge(.ports(ip(".9"), [80]), at: start + 300)
        #expect(merger.devices[0].openPorts == [80])
        #expect(merger.devices[0].evidence.filter { $0.source == .port }.map(\.value) == ["80"])
        #expect(merger.devices[0].kind == .unknown)
    }

    @Test func aFloodOfAnnouncementsCannotGrowADeviceWithoutLimit() {
        var merger = DeviceMerger(registry: registry)
        for round in 0..<40 {
            var text: [String: String] = [:]
            for key in 0..<60 { text["k\(key)"] = "v\(round)" }
            merger.merge(.service(announcement("Flood", host: "flood.local", at: [ip(".66")], text: text), addresses: [ip(".66")]), at: start)
        }
        #expect(merger.devices[0].evidence.count <= DeviceMerger.evidenceLimit)
    }

    @Test func aRememberedDeviceWhoseAddressWentToAnotherDeviceIsKeptApartWithoutIt() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.service(announcement("TV", host: "tv.local", at: [ip(".50")]), addresses: [ip(".50")]), at: start)
        let remembered = Device(
            id: "host:cam.local", addresses: [ip(".50")], evidence: [Evidence(source: .bonjour, key: "host", value: "cam.local")],
            userName: "Porch", firstSeen: start - 864_000, lastSeen: start - 600)
        merger.merge(.remembered(remembered), at: start)
        #expect(merger.devices.count == 2)
        #expect(merger.device(at: ip(".50"))?.id == "host:tv.local")
        #expect(merger.devices.first { $0.id == "host:cam.local" }?.addresses == [])
        #expect(merger.device(at: ip(".50"))?.userName == nil)
    }

    @Test func aRememberedDeviceIsIdentifiedAfreshFromWhatItSaid() {
        var merger = DeviceMerger(registry: registry)
        let remembered = Device(
            id: "host:sams-iphone13-pro-max.local", addresses: [ip(".77")],
            evidence: [Evidence(source: .bonjour, key: "host", value: "Sams-iPhone13-Pro-Max.local")],
            firstSeen: start - 864_000, lastSeen: start - 600)
        merger.merge(.remembered(remembered), at: start)
        #expect(merger.devices.first?.kind == .phone)
        #expect(merger.devices.first?.kindIsGuess == true)
        #expect(merger.devices.first?.maker == "Apple")
        #expect(merger.devices.first?.id == "host:sams-iphone13-pro-max.local")
    }

    @Test func aRememberedDeviceKnownOnlyByAnAddressNowInUseIsForgotten() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.service(announcement("TV", host: "tv.local", at: [ip(".50")]), addresses: [ip(".50")]), at: start)
        let remembered = Device(id: "ip:192.168.1.50", addresses: [ip(".50")], userName: "Porch", firstSeen: start - 864_000, lastSeen: start - 600)
        merger.merge(.remembered(remembered), at: start)
        #expect(merger.devices.map(\.id) == ["host:tv.local"])
        #expect(merger.devices[0].userName == nil)
    }

    @Test func aRememberedDeviceKeepsItsNameAndStartsOutNotAnswering() {
        var merger = DeviceMerger(registry: registry)
        let remembered = Device(
            id: "ip:192.168.1.85", addresses: [ip(".85")], userName: "Porch cam", firstSeen: start - 864_000,
            lastSeen: start - 3600, lastReplyMs: 40)
        merger.merge(.remembered(remembered), at: start)
        #expect(merger.devices[0].lastReplyMs == nil)
        merger.merge(.ping(ip(".85"), milliseconds: 30), at: start)
        #expect(merger.devices.count == 1)
        #expect(merger.devices[0].userName == "Porch cam")
        #expect(merger.devices[0].firstSeen == start - 864_000)
        #expect(merger.devices[0].lastSeen == start)
    }
}

@Suite struct ScannerTests {
    private func device(_ scanner: NetworkScanner, at address: IPv4) async -> Device? {
        await scanner.current.devices.first { $0.addresses.contains(address) }
    }

    @Test func listeningNeverSweepsOrProbes() async {
        let kit = Kit()
        kit.neighbours.entries = [NeighbourEntry(address: ip(".20"), hardwareAddress: wyze)]
        kit.upnp.devices = [gateway()]
        kit.pinger.replies = [ip(".1"): 1, ip(".20"): 5, ip(".50"): 3, ip(".77"): 9]
        let scanner = kit.scanner()
        await scanner.cycle()
        await scanner.absorb(announcement("TV", host: "tv.local", at: [ip(".50")]))
        await scanner.cycle()

        #expect(Set(kit.pinger.asked.all) == [ip(".1"), ip(".20"), ip(".50")])
        #expect(kit.ports.calls.count == 0)
        #expect(kit.web.calls.count == 0)
        #expect(kit.greetings.calls.count == 0)
        #expect(kit.router.calls.count == 0)
        let snapshot = await scanner.current
        #expect(snapshot.state == .listening)
        #expect(snapshot.devices.count == 3)
        #expect(snapshot.devices.allSatisfy { $0.lastReplyMs != nil })
    }

    @Test func theScannerShowsAMacOnTwoInterfacesOnce() async {
        let kit = Kit()
        kit.subnet = Subnet(own: ip(".178"), router: ip(".1"), prefixLength: 24, others: [ip(".164")])
        kit.upnp.devices = [gateway()]
        kit.pinger.replies = [ip(".1"): 1, ip(".164"): 2, ip(".178"): 2]
        let scanner = kit.scanner()
        await scanner.cycle()
        await scanner.absorb(announcement("Den Mac", host: "den-mac.local", at: [ip(".164")]))
        await scanner.cycle()
        let snapshot = await scanner.current
        #expect(snapshot.devices.filter { !$0.addresses.contains(ip(".1")) }.count == 1)
        #expect(await device(scanner, at: ip(".178"))?.deviceName == "Den Mac")
        // The picture says which addresses are this Mac's, so the app can tell what this Mac itself offers.
        #expect(snapshot.thisMac == [ip(".178"), ip(".164")])
        // And where the network's edges are, so the app can tell whether an address is on it.
        #expect(snapshot.subnet == kit.subnet)
    }

    @Test func hardwareAddressesFromAnApprovedReadNameTheMakerOfDevicesAlreadyShown() async {
        let kit = Kit()
        kit.upnp.devices = [gateway()]
        kit.pinger.replies = [ip(".1"): 1, ip(".20"): 5]
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(await device(scanner, at: ip(".20"))?.maker == nil)
        let network = await scanner.current.networkID
        let gained = await scanner.absorb(neighbours: [
            NeighbourEntry(address: ip(".20"), hardwareAddress: wyze),
            NeighbourEntry(address: ip(".77"), hardwareAddress: other),  // the Mac remembers it; the app has not seen it
            NeighbourEntry(address: IPv4("10.9.9.9")!, hardwareAddress: other),  // not on this network
            NeighbourEntry(address: ip(".1"), hardwareAddress: nil),
        ])
        #expect(gained == 1)
        #expect(await device(scanner, at: ip(".20"))?.maker == "Wyze")
        #expect(await device(scanner, at: ip(".20"))?.hardwareAddress == wyze)
        #expect(await device(scanner, at: ip(".77")) == nil)
        // The network keeps its name, so its saved devices and the owner's say-so stay where they are.
        #expect(await scanner.current.networkID == network)
        // While only listening nothing is taken in: the read belongs to a network the owner vouched for.
        let quiet = Kit()
        quiet.upnp.devices = [gateway()]
        quiet.pinger.replies = [ip(".1"): 1]
        let listener = quiet.scanner()
        await listener.cycle()
        #expect(await listener.absorb(neighbours: [NeighbourEntry(address: ip(".1"), hardwareAddress: wyze)]) == 0)
    }

    @Test func lookingCloselyUsesEverySourceOneConnectionAtATimePerDevice() async {
        let kit = Kit()
        kit.upnp.devices = [gateway()]
        kit.pinger.replies = [ip(".1"): 1, ip(".20"): 5, ip(".30"): 7]
        kit.ports.open = [ip(".1"): [22, 80, 443], ip(".20"): [80]]
        kit.names.names = [ip(".20"): "porch-cam.lan"]
        kit.router.result = RouterReport(connected: true, mappings: [])
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()

        #expect(Set(kit.pinger.asked.all).count == 254)
        #expect(kit.ports.calls.all.sorted() == [ip(".1"), ip(".20"), ip(".30")])
        #expect(!kit.log.sawOverlap)
        #expect(Set(kit.web.calls.all) == ["192.168.1.1:80:false", "192.168.1.1:443:true", "192.168.1.20:80:false"])
        #expect(kit.greetings.calls.all == ["192.168.1.1:22"])
        #expect(kit.router.calls.all == [ip(".1")])
        #expect(Set(kit.names.asked.all) == [ip(".1"), ip(".20"), ip(".30")])
        #expect(Set(kit.names.routers.all) == [ip(".1")])

        let snapshot = await scanner.current
        #expect(snapshot.state == .lookingClosely)
        #expect(snapshot.router == RouterReport(connected: true, mappings: []))
        let camera = await device(scanner, at: ip(".20"))
        #expect(camera?.kind == .camera)
        #expect(camera?.openPorts == [80])
        let router = await device(scanner, at: ip(".1"))
        #expect(router?.kind == .router)
        #expect(router?.evidence.contains(Evidence(source: .web, key: "title", value: "Front page")) == true)
        #expect(router?.evidence.contains(Evidence(source: .greeting, key: "22", value: "SSH-2.0-Test_1.0")) == true)
    }

    @Test func aCloseLookIsRepeatedEveryFiveMinutesAndPresenceEvery45Seconds() async {
        let kit = Kit()
        kit.upnp.devices = [gateway()]
        kit.pinger.replies = [ip(".20"): 5]
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(kit.ports.calls.count == 1)

        kit.pinger.asked.reset()
        kit.clock.advance(45)
        await scanner.cycle()
        #expect(Set(kit.pinger.asked.all) == [ip(".1"), ip(".20")])
        #expect(kit.ports.calls.count == 1)

        // Five minutes on, with the Mac awake throughout (a longer gap counts as sleep).
        kit.clock.advance(130)
        await scanner.cycle()
        #expect(kit.ports.calls.count == 1)
        kit.pinger.asked.reset()
        kit.clock.advance(130)
        await scanner.cycle()
        #expect(Set(kit.pinger.asked.all).count == 254)
        #expect(kit.ports.calls.count == 2)
    }

    @Test func noNetworkMeansNothingIsSent() async {
        let kit = Kit()
        kit.subnet = nil
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(await scanner.current.state == .noNetwork)
        #expect(await scanner.current.devices.isEmpty)
        #expect(kit.access.calls.count + kit.neighbours.calls.count + kit.upnp.calls.count + kit.browser.starts.count == 0)
        #expect(kit.pinger.asked.count + kit.ports.calls.count + kit.names.asked.count == 0)
    }

    @Test(.timeLimit(.minutes(1))) func whenBlockedItAsksAgainEveryTwoSecondsWithoutSpinning() async {
        let kit = Kit()
        kit.access.allowed = false
        let naps = CallLog<Duration>()
        let box = ScannerBox()
        var timing = NetworkScanner.Timing()
        timing.sleep = { duration in
            if naps.add(duration) >= 3 { await box.scanner?.stop() }
        }
        let scanner = kit.scanner(timing: timing)
        box.scanner = scanner
        await scanner.run(level: .lookClosely)

        #expect(naps.all == [.seconds(2), .seconds(2), .seconds(2)])
        #expect(kit.access.calls.count == 3)
        #expect(kit.neighbours.calls.count + kit.upnp.calls.count + kit.browser.starts.count + kit.pinger.asked.count == 0)
        #expect(await scanner.current.state == .blocked)
        #expect(await scanner.current.devices.isEmpty)
    }

    /// On first launch macOS refuses the app until the owner clicks Allow. They are watching the window then.
    @Test(.timeLimit(.minutes(1))) func beingAllowedIsNoticedWithinMomentsAndTheListFillsIn() async {
        let kit = Kit()
        kit.access.allowed = false
        kit.upnp.devices = [gateway()]
        let naps = CallLog<Duration>()
        let box = ScannerBox()
        var timing = NetworkScanner.Timing()
        timing.sleep = { duration in
            // Allow is clicked during the second pause.
            switch naps.add(duration) {
            case 2: kit.access.allowed = true
            case 3...: await box.scanner?.stop()
            default: break
            }
        }
        let scanner = kit.scanner(timing: timing)
        box.scanner = scanner
        await scanner.run(level: .listen)

        #expect(naps.all == [.seconds(2), .seconds(2), .seconds(45)])
        #expect(await scanner.current.state == .listening)
        #expect(await scanner.current.devices.map(\.id) == ["ip:192.168.1.1"])
    }

    @Test(.timeLimit(.minutes(1))) func joiningANetworkIsNoticedWithinMoments() async {
        let kit = Kit()
        let home = kit.subnet
        kit.subnet = nil
        kit.upnp.devices = [gateway()]
        let naps = CallLog<Duration>()
        let box = ScannerBox()
        var timing = NetworkScanner.Timing()
        timing.sleep = { duration in
            switch naps.add(duration) {
            case 1: kit.subnet = home
            default: await box.scanner?.stop()
            }
        }
        let scanner = kit.scanner(timing: timing)
        box.scanner = scanner
        await scanner.run(level: .listen)

        #expect(naps.all == [.seconds(2), .seconds(45)])
        #expect(await scanner.current.state == .listening)
        #expect(await scanner.current.devices.count == 1)
    }

    @Test func theNetworkIsKnownByItsRoutersIdentifier() async {
        let kit = Kit()
        kit.upnp.devices = [gateway(identifier: "uuid:abc")]
        let scanner = kit.scanner()
        await scanner.cycle()
        #expect(await scanner.current.networkID == NetworkID(value: "upnp:uuid:abc", isStrong: true))
    }

    @Test func aRouterWithNoIdentifierGivesOnlyAWeakNetworkIdentity() async {
        let kit = Kit()
        kit.upnp.devices = [gateway(identifier: nil)]
        let scanner = kit.scanner()
        await scanner.cycle()
        #expect(await scanner.current.networkID == NetworkID(value: "gateway:192.168.1.1/24", isStrong: false))
    }

    @Test func anythingPointingOutsideTheNetworkIsDropped() async throws {
        let kit = Kit()
        let outside = try #require(IPv4("8.8.8.8"))
        kit.upnp.devices = [UPnPDevice(address: outside, reply: SSDPReply(location: nil, server: nil, searchTarget: nil, usn: nil), description: nil)]
        kit.neighbours.entries = [NeighbourEntry(address: outside, hardwareAddress: other)]
        kit.pinger.replies = [outside: 20]
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        await scanner.absorb(announcement("Evil", host: "evil.local", at: [outside]))
        kit.clock.advance(100)
        await scanner.cycle()
        #expect(await scanner.current.state == .lookingClosely)

        #expect(!kit.pinger.asked.all.contains(outside))
        #expect(!kit.ports.calls.all.contains(outside))
        #expect(!kit.names.asked.all.contains(outside))
        #expect(await scanner.current.devices.isEmpty)
    }

    @Test func theInventoryIsRememberedUnderAStrongIdentity() async {
        let kit = Kit()
        kit.upnp.devices = [gateway()]
        kit.pinger.replies = [ip(".1"): 1]
        kit.store.stored["upnp:uuid:router-1"] = [
            Device(id: "host:old.local", addresses: [ip(".99")], evidence: [Evidence(source: .bonjour, key: "host", value: "old.local")],
                   userName: "Garage sensor", firstSeen: kit.clock.now - 864_000, lastSeen: kit.clock.now - 7200, lastReplyMs: 12)
        ]
        let scanner = kit.scanner(storing: true)
        await scanner.cycle()

        let remembered = await scanner.current.devices.first { $0.id == "host:old.local" }
        #expect(remembered?.userName == "Garage sensor")
        #expect(remembered?.lastReplyMs == nil)
        #expect(kit.store.loads.all == ["upnp:uuid:router-1"])
        #expect(kit.store.saves.all.last?.network == "upnp:uuid:router-1")
        #expect(kit.store.saves.all.last?.devices.count == 2)
    }

    @Test func nothingIsStoredUnderAWeakIdentity() async {
        let kit = Kit()
        kit.neighbours.entries = [NeighbourEntry(address: ip(".20"), hardwareAddress: wyze)]
        let scanner = kit.scanner(storing: true)
        await scanner.cycle()
        #expect(await scanner.current.devices.count == 1)
        #expect(kit.store.loads.count == 0)
        #expect(kit.store.saves.count == 0)
    }

    @Test func switchingToACloseLookStartsProbing() async {
        let kit = Kit()
        kit.neighbours.entries = [NeighbourEntry(address: ip(".20"), hardwareAddress: wyze)]
        kit.pinger.replies = [ip(".20"): 5]
        let scanner = kit.scanner()
        await scanner.cycle()
        #expect(kit.ports.calls.count == 0)
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(kit.ports.calls.all == [ip(".20")])
        #expect(await scanner.current.state == .lookingClosely)
    }

    @Test(.timeLimit(.minutes(1))) func announcementsHeardByTheBrowserReachTheSnapshot() async {
        let kit = Kit()
        kit.browser.toYield = [announcement("Family Room", host: "tv.local", at: [ip(".50")], text: ["model": "AppleTV14,1"])]
        let scanner = kit.scanner()
        await scanner.cycle()
        var found: Device?
        for _ in 0..<200 where found == nil {
            found = await scanner.current.devices.first { $0.id == "host:tv.local" }
            if found == nil { try? await Task.sleep(for: .milliseconds(10)) }
        }
        #expect(found?.kind == .setTopBox)
        #expect(found?.maker == "Apple")
    }

    @Test func aBrandTheOwnerGivesShowsAtOnceAndReachesTheStore() async {
        let kit = Kit()
        kit.upnp.devices = [gateway()]
        let scanner = kit.scanner(storing: true)
        await scanner.cycle()
        await scanner.rename("ip:192.168.1.1", to: nil, kind: nil, maker: "eero")
        #expect(await scanner.current.devices.first?.maker == "eero")
        #expect(kit.store.brands.all == ["ip:192.168.1.1|eero"])
    }

    @Test func renamingAndForgettingShowAtOnceAndReachTheStore() async {
        let kit = Kit()
        kit.upnp.devices = [gateway()]
        let scanner = kit.scanner(storing: true)
        await scanner.cycle()
        await scanner.rename("ip:192.168.1.1", to: "Router", kind: nil, maker: nil)
        #expect(await scanner.current.devices.first?.userName == "Router")
        #expect(kit.store.renames.all == ["ip:192.168.1.1|Router"])
        await scanner.forget("ip:192.168.1.1")
        #expect(await scanner.current.devices.isEmpty)
        #expect(kit.store.forgets.all == ["ip:192.168.1.1"])
    }
}

/// A close look is for the network the user vouched for. These cover the Mac ending up on another one.
@Suite struct CloseLookSafetyTests {
    @Test func aRouterWithADifferentIdentifierEndsTheCloseLook() async {
        let kit = Kit()
        kit.upnp.devices = [gateway(identifier: "uuid:home")]
        kit.pinger.replies = [ip(".20"): 5]
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(kit.ports.calls.all == [ip(".20")])

        kit.upnp.devices = [gateway(identifier: "uuid:cafe")]
        kit.pinger.replies = [ip(".20"): 5, ip(".30"): 7]
        kit.pinger.asked.reset()
        kit.clock.advance(45)
        await scanner.cycle()

        #expect(kit.ports.calls.all == [ip(".20")])
        #expect(kit.pinger.asked.count < 10)
        let snapshot = await scanner.current
        #expect(snapshot.state == .listening)
        #expect(snapshot.networkID == NetworkID(value: "upnp:uuid:cafe", isStrong: true))
        #expect(snapshot.devices.map(\.id) == ["ip:192.168.1.1"])
    }

    @Test func aNetworkThatStopsNamingItselfIsTreatedAsADifferentOne() async {
        let kit = Kit()
        kit.upnp.devices = [gateway(identifier: "uuid:home")]
        kit.pinger.replies = [ip(".20"): 5]
        let scanner = kit.scanner(storing: true)
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(kit.ports.calls.count == 1)
        let saved = kit.store.saves.count

        kit.upnp.devices = []
        kit.pinger.asked.reset()
        for _ in 0..<3 {
            kit.clock.advance(45)
            await scanner.cycle()
        }
        #expect(kit.ports.calls.count == 1)
        #expect(Set(kit.pinger.asked.all).isSubset(of: [ip(".1")]))
        #expect(kit.store.saves.count == saved)
        let snapshot = await scanner.current
        #expect(snapshot.state == .listening)
        #expect(snapshot.networkID == NetworkID(value: "gateway:192.168.1.1/24", isStrong: false))
        #expect(snapshot.devices.isEmpty)
    }

    @Test func aNetworkKnownOnlyByItsNumberingLosesTheCloseLookWhenTheMacSleeps() async {
        let kit = Kit()
        kit.neighbours.entries = [NeighbourEntry(address: ip(".20"), hardwareAddress: wyze)]
        kit.pinger.replies = [ip(".20"): 5]
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(kit.ports.calls.count == 1)
        #expect(await scanner.current.state == .lookingClosely)

        kit.clock.advance(3600)
        kit.pinger.asked.reset()
        await scanner.cycle()
        #expect(kit.ports.calls.count == 1)
        #expect(Set(kit.pinger.asked.all) == [ip(".20")])
        #expect(await scanner.current.state == .listening)
    }

    @Test func joiningADifferentSubnetEndsTheCloseLook() async throws {
        let kit = Kit()
        kit.upnp.devices = [gateway()]
        kit.pinger.replies = [ip(".20"): 5]
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(kit.ports.calls.count == 1)

        kit.subnet = Subnet(own: try #require(IPv4("10.0.0.5")), router: IPv4("10.0.0.1"), prefixLength: 24)
        kit.upnp.devices = []
        kit.pinger.asked.reset()
        kit.clock.advance(45)
        await scanner.cycle()
        #expect(kit.ports.calls.count == 1)
        #expect(kit.pinger.asked.count == 0)
        let snapshot = await scanner.current
        #expect(snapshot.state == .listening)
        #expect(snapshot.devices.isEmpty)
        #expect(snapshot.networkID == NetworkID(value: "gateway:10.0.0.1/24", isStrong: false))
    }

    @Test func aNetworkThatNamesItselfLaterKeepsTheCloseLook() async {
        let kit = Kit()
        kit.pinger.replies = [ip(".1"): 1, ip(".20"): 5]
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(await scanner.current.networkID?.isStrong == false)

        kit.upnp.devices = [gateway()]
        kit.clock.advance(45)
        await scanner.cycle()
        #expect(await scanner.current.networkID == NetworkID(value: "upnp:uuid:router-1", isStrong: true))
        #expect(await scanner.current.state == .lookingClosely)
    }
}

/// From the independent review: a pass must stop as soon as the Mac is no longer where the pass began.
@Suite struct MovingNetworkTests {
    private func home(_ kit: Kit) {
        kit.upnp.devices = [gateway(identifier: "uuid:home")]
        var replies: [IPv4: Double] = [:]
        for last in 20..<34 { replies[ip(".\(last)")] = 5 }
        kit.pinger.replies = replies
    }

    @Test func aPassStopsProbingOnceTheMacIsOnAnotherNetwork() async throws {
        let kit = Kit()
        home(kit)
        let elsewhere = Subnet(own: try #require(IPv4("10.0.0.5")), router: IPv4("10.0.0.1"), prefixLength: 24)
        kit.ports.onCall = { [network = kit.network] count in if count == 3 { network.value = elsewhere } }
        let scanner = kit.scanner(storing: true)
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()

        // Six devices are looked at together; only the six already under way finish.
        #expect(kit.ports.calls.count == 6)
        #expect(kit.store.saves.count == 0)
        let snapshot = await scanner.current
        #expect(snapshot.state == .listening)
        #expect(snapshot.devices.isEmpty)
        #expect(snapshot.networkID == NetworkID(value: "gateway:10.0.0.1/24", isStrong: false))
    }

    @Test func aPassStopsWhenTheMacSleptInTheMiddleOfIt() async {
        let kit = Kit()
        home(kit)
        kit.ports.onCall = { [clock = kit.clock] count in if count == 3 { clock.advance(3600) } }
        let scanner = kit.scanner(storing: true)
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()

        #expect(kit.ports.calls.count == 6)
        #expect(kit.store.saves.all.allSatisfy { $0.devices.allSatisfy { $0.openPorts.isEmpty && $0.lastReplyMs == nil } })
        #expect(await scanner.current.state == .listening)
    }

    @Test func aRouterThatIsSlowToAnswerIsNotMistakenForSleep() async {
        let kit = Kit()
        home(kit)
        kit.router.result = RouterReport(connected: true, mappings: [])
        // A router with a long list of open ports can take minutes to read them all out.
        kit.router.onAsk = { [clock = kit.clock] in clock.advance(200) }
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        let snapshot = await scanner.current
        #expect(snapshot.state == .lookingClosely)
        #expect(snapshot.router == RouterReport(connected: true, mappings: []))
        #expect(kit.ports.calls.count == 14)
    }

    @Test func whereTheMacIsIsReadAtMostOnceEveryFewSecondsDuringAPass() async {
        let kit = Kit()
        home(kit)
        var timing = Kit.noWaiting
        timing.placeCheck = .seconds(2)
        let scanner = kit.scanner(timing: timing)
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        // The test clock stands still, so this whole pass happens in one instant.
        #expect(kit.ports.calls.count == 14)
        #expect(kit.placeReads.count <= 2)
    }

    @Test func wakingFromALongSleepForgetsWhatWasAnnouncedEvenOnANamedNetwork() async {
        let kit = Kit()
        kit.upnp.devices = [gateway(identifier: "uuid:home")]
        kit.pinger.replies = [ip(".50"): 3]
        let scanner = kit.scanner()
        await scanner.cycle()
        await scanner.absorb(announcement("TV", host: "tv.local", at: [ip(".50")]))
        await scanner.cycle()
        #expect(await scanner.current.devices.count == 2)

        // Asleep for three hours, then awake on a network numbered the same way whose router says nothing.
        kit.upnp.devices = []
        kit.clock.advance(3 * 3600)
        kit.pinger.asked.reset()
        kit.names.asked.reset()
        await scanner.cycle()

        #expect(kit.pinger.asked.count == 0)
        #expect(kit.names.asked.count == 0)
        let snapshot = await scanner.current
        #expect(snapshot.devices.isEmpty)
        #expect(snapshot.networkID == NetworkID(value: "gateway:192.168.1.1/24", isStrong: false))
    }

    @Test func aPassInWhichTheNetworkDoesNotNameItselfSendsNothingMore() async {
        let kit = Kit()
        kit.upnp.devices = [gateway(identifier: "uuid:home")]
        kit.pinger.replies = [ip(".1"): 1, ip(".50"): 3]
        let scanner = kit.scanner()
        await scanner.cycle()
        await scanner.absorb(announcement("TV", host: "tv.local", at: [ip(".50")]))

        kit.upnp.devices = []
        kit.clock.advance(45)
        kit.pinger.asked.reset()
        kit.names.asked.reset()
        await scanner.cycle()

        #expect(kit.pinger.asked.count == 0)
        #expect(kit.names.asked.count == 0)
        let snapshot = await scanner.current
        #expect(snapshot.devices.count == 2)
        #expect(snapshot.networkID == NetworkID(value: "upnp:uuid:home", isStrong: true))
    }

    @Test(.timeLimit(.minutes(1))) func afterStartingOverWhatBonjourAnnouncesIsHeardAgain() async {
        let kit = Kit()
        kit.browser.keepOpen = true
        kit.browser.toYield = [announcement("Family Room", host: "tv.local", at: [ip(".50")])]
        let scanner = kit.scanner()
        func heard() async -> Bool {
            for _ in 0..<200 {
                if await scanner.current.devices.contains(where: { $0.id == "host:tv.local" }) { return true }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return false
        }
        await scanner.cycle()
        #expect(await heard())

        // Asleep for an hour: a network known only by its numbering starts over.
        kit.clock.advance(3600)
        await scanner.cycle()
        #expect(await heard())
        #expect(kit.browser.starts.count == 2)
        await scanner.stop()
    }
}

/// From the independent review: a close look belongs to the network the user was looking at when they asked.
@Suite struct VouchedNetworkTests {
    private let home = NetworkID(value: "upnp:uuid:home", isStrong: true)

    private func kit() -> Kit {
        let kit = Kit()
        kit.upnp.devices = [gateway(identifier: "uuid:home")]
        kit.pinger.replies = [ip(".20"): 5]
        return kit
    }

    @Test func aCloseLookAskedForAnotherNetworkIsIgnored() async {
        let kit = kit()
        let scanner = kit.scanner()
        await scanner.cycle()
        // The window still showed the network the Mac was on a moment ago.
        await scanner.setLevel(.lookClosely, on: NetworkID(value: "upnp:uuid:cafe", isStrong: true))
        kit.clock.advance(45)
        await scanner.cycle()
        #expect(kit.ports.calls.count == 0)
        let snapshot = await scanner.current
        #expect(snapshot.state == .listening)
        #expect(snapshot.lookedCloselyAt == nil)
    }

    @Test func aCloseLookAskedForTheNetworkTheMacIsOnRunsAndIsReportedAsHavingRunThere() async {
        let kit = kit()
        let scanner = kit.scanner()
        await scanner.cycle()
        #expect(await scanner.current.lookedCloselyAt == nil)
        await scanner.setLevel(.lookClosely, on: home)
        kit.clock.advance(45)
        await scanner.cycle()
        #expect(kit.ports.calls.all == [ip(".20")])
        #expect(await scanner.current.lookedCloselyAt == home)

        await scanner.setLevel(.listen)
        kit.clock.advance(45)
        await scanner.cycle()
        #expect(await scanner.current.lookedCloselyAt == nil)
    }

    @Test func aCloseLookIsNotReportedForANetworkThatHasNotNamedItselfSinceTheMacWoke() async {
        let kit = kit()
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(await scanner.current.lookedCloselyAt == home)

        // Asleep for three hours; awake where the router says nothing about itself.
        kit.upnp.devices = []
        kit.clock.advance(3 * 3600)
        await scanner.cycle()
        let snapshot = await scanner.current
        #expect(snapshot.lookedCloselyAt == nil)
        #expect(snapshot.state == .listening)
    }
}

/// From the independent review: which device may say what network this is.
@Suite struct NetworkIdentityTests {
    private let home = NetworkID(value: "upnp:uuid:home", isStrong: true)
    private let weak = NetworkID(value: "gateway:192.168.1.1/24", isStrong: false)

    @Test func onlyTheRouterMayNameTheNetwork() async {
        let kit = Kit()
        kit.upnp.devices = [gateway(".77", identifier: "uuid:impostor")]
        let scanner = kit.scanner()
        await scanner.cycle()
        #expect(await scanner.current.networkID == weak)
    }

    @Test func aDescriptionAtTheRoutersAddressThatIsNotAGatewayDoesNotNameTheNetwork() async {
        let kit = Kit()
        kit.upnp.devices = [described(".1", identifier: "uuid:wps")]
        let scanner = kit.scanner()
        await scanner.cycle()
        #expect(await scanner.current.networkID == weak)
    }

    @Test func aRouterServingTwoGatewayDescriptionsIsOneNetworkWhicheverOneAnswers() async {
        let kit = Kit()
        let second = described(
            ".1", type: "urn:schemas-upnp-org:device:InternetGatewayDevice:1", identifier: "uuid:b", name: "Router", port: 49153)
        kit.upnp.devices = [gateway(identifier: "uuid:a"), second]
        kit.pinger.replies = [ip(".20"): 5]
        let scanner = kit.scanner(storing: true)
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        let named = NetworkID(value: "upnp:uuid:a", isStrong: true)
        #expect(await scanner.current.networkID == named)
        let saved = kit.store.saves.count

        kit.upnp.devices = [second]
        kit.clock.advance(45)
        await scanner.cycle()
        var snapshot = await scanner.current
        #expect(snapshot.networkID == named)
        #expect(snapshot.state == .lookingClosely)
        #expect(kit.store.saves.count == saved + 1)

        // A router giving a name never heard here is another router.
        kit.upnp.devices = [gateway(identifier: "uuid:c")]
        kit.clock.advance(45)
        await scanner.cycle()
        snapshot = await scanner.current
        #expect(snapshot.networkID == NetworkID(value: "upnp:uuid:c", isStrong: true))
        #expect(snapshot.state == .listening)
    }

    @Test func missingTheGatewayOnceIsAPassWithoutANameNotANewNetwork() async {
        let kit = Kit()
        let second = described(".1", identifier: "uuid:wps")
        kit.upnp.devices = [gateway(identifier: "uuid:home"), second]
        kit.pinger.replies = [ip(".20"): 5]
        let scanner = kit.scanner(storing: true)
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(await scanner.current.networkID == home)
        let saved = kit.store.saves.count

        kit.upnp.devices = [second]
        kit.clock.advance(45)
        await scanner.cycle()
        var snapshot = await scanner.current
        #expect(snapshot.networkID == home)
        #expect(snapshot.state == .lookingClosely)
        #expect(snapshot.devices.count == 2)
        #expect(kit.store.loads.all == ["upnp:uuid:home"])
        #expect(kit.store.saves.count == saved)

        kit.upnp.devices = [gateway(identifier: "uuid:home"), second]
        kit.clock.advance(45)
        await scanner.cycle()
        snapshot = await scanner.current
        #expect(snapshot.networkID == home)
        #expect(snapshot.state == .lookingClosely)
        #expect(kit.store.saves.count == saved + 1)
    }
}

/// From the independent review: what the merger does with Bonjour and UPnP facts that change.
@Suite struct ChangingFactsTests {
    @Test func aDifferentHostAnnouncingAtAnAddressIsADifferentDevice() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.service(announcement("Printer", type: "_ipp._tcp", host: "x.local", at: [ip(".50")]), addresses: [ip(".50")]), at: start)
        merger.rename("host:x.local", to: "Office printer", kind: nil, maker: nil)
        // An hour later, with nothing heard from the printer since, the address is somebody else's.
        merger.merge(.service(announcement("Speaker", host: "y.local", at: [ip(".50")]), addresses: [ip(".50")]), at: start + 3600)

        #expect(merger.devices.count == 2)
        let speaker = merger.device(at: ip(".50"))
        #expect(speaker?.id == "host:y.local")
        #expect(speaker?.userName == nil)
        #expect(speaker?.deviceName == "Speaker")
        let printer = merger.devices.first { $0.id == "host:x.local" }
        #expect(printer?.addresses == [])
        #expect(printer?.userName == "Office printer")
    }

    @Test func aDeviceAnnouncingUnderTwoHostNamesStaysOneDevice() {
        var merger = DeviceMerger(registry: registry)
        // Televisions that speak both AirPlay and Cast often give each its own host name.
        for round in 0..<3 {
            let at = start + Double(round) * 60
            merger.merge(.service(announcement("Family room", host: "family-room.local", at: [ip(".216")]), addresses: [ip(".216")]), at: at)
            if round == 0 { merger.rename("host:family-room.local", to: "Big TV", kind: nil, maker: nil) }
            merger.merge(
                .service(announcement("Family room", type: "_googlecast._tcp", host: "0f3a9c.local", at: [ip(".216")]), addresses: [ip(".216")]),
                at: at + 30)
        }
        #expect(merger.devices.count == 1)
        #expect(merger.devices.first?.addresses == [ip(".216")])
        #expect(merger.devices.first?.userName == "Big TV")
        let hosts = Set(merger.devices.first?.evidence.filter { $0.key == "host" }.map(\.value) ?? [])
        #expect(hosts == ["family-room.local", "0f3a9c.local"])
    }

    @Test func aRenamedServiceShowsItsNewName() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.service(announcement("Living Room", host: "tv.local", at: [ip(".50")]), addresses: [ip(".50")]), at: start)
        merger.merge(.service(announcement("Bedroom", host: "tv.local", at: [ip(".50")]), addresses: [ip(".50")]), at: start + 60)
        #expect(merger.devices.count == 1)
        #expect(merger.devices[0].deviceName == "Bedroom")
        #expect(!merger.devices[0].evidence.contains { $0.key == "name" && $0.value == "Living Room" })
    }

    @Test func textThatChangesAllTheTimeDoesNotCrowdOutOtherFacts() {
        var merger = DeviceMerger(registry: registry)
        for round in 0..<600 {
            let record = announcement("TV", host: "tv.local", at: [ip(".50")], text: ["model": "AppleTV14,1", "state": "\(round)"])
            merger.merge(.service(record, addresses: [ip(".50")]), at: start + Double(round))
        }
        merger.merge(.routerName(ip(".50"), "family-room.lan"), at: start + 700)
        merger.merge(.ports(ip(".50"), [80, 7000]), at: start + 700)

        let device = merger.devices[0]
        #expect(device.evidence.count < 20)
        #expect(device.evidence.contains(Evidence(source: .bonjour, key: "text.state", value: "599")))
        #expect(device.evidence.contains(Evidence(source: .routerName, key: "name", value: "family-room.lan")))
        #expect(device.evidence.filter { $0.source == .port }.count == 2)
        #expect(device.kind == .setTopBox)
    }

    @Test func aDeviceServingTwoUPnPDescriptionsKeepsBothAndUpdatesEach() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.upnp(gateway(".1")), at: start)
        merger.merge(.upnp(described(".1", identifier: "uuid:wps")), at: start)
        let renamed = described(
            ".1", type: "urn:schemas-upnp-org:device:InternetGatewayDevice:2", identifier: "uuid:router-1", name: "Renamed router", port: 49152)
        merger.merge(.upnp(renamed), at: start + 60)

        #expect(merger.devices.count == 1)
        let names = merger.devices[0].evidence.filter { $0.source == .upnp && $0.key == "friendlyName" }.map(\.value)
        #expect(Set(names) == ["Renamed router", "WPS Access Point"])
        #expect(merger.devices[0].kind == .router)
    }

    @Test func aRememberedDeviceIsNotGivenToAStrangerAtItsOldAddress() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.ping(ip(".50"), milliseconds: 4), at: start)
        let remembered = Device(
            id: "host:den.local", addresses: [ip(".50")],
            evidence: [Evidence(source: .bonjour, key: "host", value: "den.local"), Evidence(source: .bonjour, key: "name", value: "Den TV")],
            userName: "Den TV", firstSeen: start - 2_000_000, lastSeen: start - 864_000)
        merger.merge(.remembered(remembered), at: start)

        #expect(merger.devices.count == 2)
        #expect(merger.device(at: ip(".50"))?.id == "ip:192.168.1.50")
        #expect(merger.device(at: ip(".50"))?.userName == nil)
        #expect(merger.devices.first { $0.id == "host:den.local" }?.addresses == [])

        // When the television announces itself there, the two are one device after all.
        merger.merge(.service(announcement("Den TV", host: "den.local", at: [ip(".50")]), addresses: [ip(".50")]), at: start + 5)
        #expect(merger.devices.count == 1)
        #expect(merger.devices[0].userName == "Den TV")
        #expect(merger.devices[0].firstSeen == start - 2_000_000)
    }

    @Test func aRememberedDeviceIsJoinedToTheLiveOneThatSaysTheSameUPnPName() {
        var merger = DeviceMerger(registry: registry)
        merger.merge(.upnp(gateway(".139")), at: start)
        let remembered = Device(
            id: "host:node.local", addresses: [ip(".139")],
            evidence: [Evidence(source: .bonjour, key: "host", value: "node.local"), Evidence(source: .upnp, key: "friendlyName", value: "Router")],
            userName: "Upstairs node", firstSeen: start - 864_000, lastSeen: start - 600)
        merger.merge(.remembered(remembered), at: start)

        #expect(merger.devices.count == 1)
        #expect(merger.devices[0].id == "host:node.local")
        #expect(merger.devices[0].addresses == [ip(".139")])
        #expect(merger.devices[0].userName == "Upstairs node")
        #expect(merger.devices[0].firstSeen == start - 864_000)
    }
}

/// The New tray needs to know when a network has been looked over once in full: what is found before
/// that was there all along, what turns up after it is an arrival.
@Suite struct LookedOverTests {
    private func home(_ kit: Kit) {
        kit.upnp.devices = [gateway(identifier: "uuid:home")]
        var replies: [IPv4: Double] = [:]
        for last in 20..<34 { replies[ip(".\(last)")] = 5 }
        kit.pinger.replies = replies
    }

    @Test func aNetworkIsNotLookedOverUntilAPassFinishes() async {
        let kit = Kit()
        home(kit)
        let scanner = kit.scanner()
        #expect(await scanner.current.lookedOver == nil)
        await scanner.cycle()
        #expect(await scanner.current.lookedOver == .listen)
    }

    @Test func aFinishedCloseLookCountsAsLookedOverClosely() async {
        let kit = Kit()
        home(kit)
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        #expect(await scanner.current.lookedOver == .lookClosely)
        // Going back to listening does not undo it.
        await scanner.setLevel(.listen)
        await scanner.cycle()
        #expect(await scanner.current.lookedOver == .lookClosely)
    }

    @Test func aPassGivenUpPartWayDoesNotCount() async throws {
        let kit = Kit()
        home(kit)
        let elsewhere = Subnet(own: try #require(IPv4("10.0.0.5")), router: IPv4("10.0.0.1"), prefixLength: 24)
        kit.ports.onCall = { [network = kit.network] count in if count == 3 { network.value = elsewhere } }
        let scanner = kit.scanner()
        await scanner.setLevel(.lookClosely)
        await scanner.cycle()
        // The close look was given up when the Mac moved. On the network it moved to, only listening has finished.
        #expect(await scanner.current.lookedOver != .lookClosely)
        #expect(kit.ports.calls.count == 6)
    }
}

@Suite struct NamedNetworkTests {
    @Test func aNetworkIsNeverShownUnderItsNameWithoutWhatIsRememberedOfIt() async throws {
        let kit = Kit()
        kit.upnp.devices = [gateway()]
        kit.pinger.replies = [ip(".1"): 1]
        kit.store.stored["upnp:uuid:router-1"] = [
            Device(id: "host:old.local", addresses: [ip(".99")], evidence: [Evidence(source: .bonjour, key: "host", value: "old.local")],
                   firstSeen: kit.clock.now - 864_000, lastSeen: kit.clock.now - 7200)
        ]
        let scanner = kit.scanner(storing: true)
        let seen = Box<ScanSnapshot?>(nil)
        // A service is heard while the saved inventory is still being read.
        kit.store.onLoad = {
            await scanner.absorb(ServiceRecord(
                name: "Printer", type: "_ipp._tcp", host: "printer.local", addresses: [ip(".50")], port: 631, text: [:]))
            seen.value = await scanner.current
        }
        await scanner.cycle()

        let during = try #require(seen.value)
        #expect(during.devices.contains { $0.addresses.contains(ip(".50")) })
        #expect(during.networkID?.isStrong != true || during.devices.contains { $0.id == "host:old.local" })
        // Once it has been read, both are there under the network's name.
        let after = await scanner.current
        #expect(after.networkID?.value == "upnp:uuid:router-1")
        #expect(after.devices.contains { $0.id == "host:old.local" })
        #expect(after.devices.contains { $0.addresses.contains(ip(".50")) })
    }
}
