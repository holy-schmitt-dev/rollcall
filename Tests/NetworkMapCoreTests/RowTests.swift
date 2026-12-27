import Foundation
import Testing
@testable import NetworkMapCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func device(
    _ id: String = "ip:192.168.1.20", addresses: [IPv4] = [ip(".20")], evidence: [Evidence] = [], maker: String? = nil,
    kind: DeviceKind = .unknown, guess: Bool = false, name: String? = nil, userName: String? = nil, userKind: DeviceKind? = nil,
    seenSecondsAgo: TimeInterval = 0, reply: Double? = 12, ports: [Int] = []
) -> Device {
    Device(
        id: id, addresses: addresses, evidence: evidence, maker: maker, kind: kind, kindIsGuess: guess, deviceName: name,
        userName: userName, userKind: userKind, firstSeen: now - 86_400, lastSeen: now - seenSecondsAgo, lastReplyMs: reply,
        openPorts: ports)
}

@Suite struct FallbackNameTests {
    @Test func aDeviceWithNoNameIsCalledWhatItIs() {
        #expect(device(maker: "Apple", kind: .phone, guess: true).displayName == "iPhone")
        #expect(device(maker: "Apple", kind: .tablet).displayName == "iPad")
        #expect(device(maker: "Apple", kind: .speaker).displayName == "HomePod")
        #expect(device(maker: "Apple", kind: .setTopBox).displayName == "Apple TV")
        #expect(device(maker: "Apple", kind: .watch).displayName == "Apple Watch")
        #expect(device(maker: "Apple", kind: .laptop).displayName == "MacBook")
        #expect(device(maker: "Apple", kind: .desktop).displayName == "Mac")
        #expect(device(maker: "Samsung", kind: .television).displayName == "Samsung television")
        #expect(device(kind: .camera).displayName == "Camera")
        #expect(device(maker: "Wyze").displayName == "Unnamed Wyze device")
        #expect(device().displayName == "Unknown device")
        #expect(device(maker: "Apple", kind: .phone, name: "Den phone").displayName == "Den phone")
        #expect(device(maker: "Apple", kind: .phone, name: "Den phone", userName: "Mine").displayName == "Mine")
    }

    @Test func aHomeAssistantServerIsDescribedOnceNotTwice() {
        let server = device(
            evidence: [Evidence(source: .bonjour, key: "type", value: "_home-assistant._tcp")], maker: "Home Assistant", kind: .hub,
            name: "Home Assistant")
        let summary = DeviceSummary(server, at: now)
        #expect(summary.headline == "A Home Assistant server.")
        #expect(summary.offers.contains("Home Assistant: its dashboard, with an account on it"))
        // A hub by another maker keeps the usual wording, and its name.
        let other = DeviceSummary(device(maker: "Acme", kind: .hub, name: "Den hub"), at: now)
        #expect(other.headline == "An Acme smart home hub. It goes by “Den hub”.")
    }

    @Test func appleThingsAreCalledWhatPeopleCallThem() {
        #expect(DeviceSummary(device(maker: "Apple", kind: .setTopBox, name: "Den"), at: now).headline == "An Apple TV. It goes by “Den”.")
        #expect(DeviceSummary(device(maker: "Apple", kind: .speaker, name: "Kitchen"), at: now).headline == "A HomePod. It goes by “Kitchen”.")
    }

    @Test func aHueBridgeAndABackupDiskSayWhatTheyOffer() {
        let hue = device(evidence: [Evidence(source: .bonjour, key: "type", value: "_hue._tcp")], maker: "Philips Hue", kind: .hub)
        #expect(DeviceSummary(hue, at: now).offers.contains("Philips Hue: control its lights from the Hue app"))
        let disk = device(evidence: [Evidence(source: .bonjour, key: "type", value: "_adisk._tcp")], kind: .storage)
        #expect(DeviceSummary(disk, at: now).offers.contains("Time Machine: a disk that Macs can back up to"))
    }

    @Test func theLineUnderTheNameDoesNotRepeatTheName() {
        let server = device(maker: "Home Assistant", kind: .hub, name: "Home Assistant")
        #expect(DeviceSummary(server, at: now).subtitle == "Smart home hub")
        #expect(DeviceSummary(device(maker: "Apple", kind: .phone), at: now).subtitle == "Apple")
        #expect(DeviceSummary(device(maker: "Sony", kind: .television, name: "Den"), at: now).subtitle == "Sony")
        #expect(DeviceSummary(device(), at: now).subtitle == "Maker unknown")
        #expect(DeviceSummary(device(kind: .camera, name: "Porch"), at: now).subtitle == "Camera")
    }

    @Test func aLongNameIsShortenedForTheTagOnTheDesk() {
        #expect(NameTag.short("Den TV") == "Den TV")
        #expect(NameTag.short("An extraordinarily long name for one small plug") == "An extraordinarily long nam…")
        #expect(NameTag.short("An extraordinarily long name for one small plug").count == 28)
        #expect(NameTag.short("Exactly twenty-eight letters") == "Exactly twenty-eight letters")
        #expect(NameTag.short("Twenty-seven then a space   and more") == "Twenty-seven then a space…")
    }
}

@Suite struct RowTests {
    @Test func responseTimesReadPlainly() {
        #expect(DeviceRow(device(reply: 71.08)).answersIn == "71 ms")
        #expect(DeviceRow(device(reply: 0.3)).answersIn == "Under 1 ms")
        #expect(DeviceRow(device(reply: nil)).answersIn == "No reply")
        #expect(DeviceRow(device(reply: nil)).isAnswering == false)
    }

    @Test func theBrandIsTheMakerOrUnknown() {
        #expect(DeviceRow(device(maker: "Wyze")).brand == "Wyze")
        #expect(DeviceRow(device()).brand == "Unknown")
    }

    @Test func theAddressShownIsTheLowest() {
        #expect(DeviceRow(device(addresses: [ip(".51"), ip(".9")])).address == "192.168.1.9")
    }

    @Test func aRememberedDeviceWithNoAddressSaysItIsNotConnected() {
        #expect(DeviceRow(device(addresses: [], reply: nil)).address == "Not connected")
    }

    @Test func theUsersNameAndKindLead() {
        let row = DeviceRow(device(kind: .camera, name: "WYZE CAM OG", userName: "Porch", userKind: .doorbell))
        #expect(row.name == "Porch")
        #expect(row.kind == .doorbell)
    }

    @Test func aDeviceNotHeardFromForHalfAnHourIsAway() {
        #expect(device(seenSecondsAgo: 29 * 60, reply: nil).isAway(at: now) == false)
        #expect(device(seenSecondsAgo: 30 * 60, reply: nil).isAway(at: now) == true)
        // One that is answering is here, whatever its record says.
        #expect(device(seenSecondsAgo: 3 * 86_400, reply: 12).isAway(at: now) == false)
    }

    @Test func rowsSayWhoIsAwayAndForHowLong() {
        let devices = [
            device("here", addresses: [ip(".9")]), device("quiet", addresses: [ip(".10")], seenSecondsAgo: 600, reply: nil),
            device("gone", addresses: [ip(".11")], seenSecondsAgo: 3 * 86_400, reply: nil),
            device("out", addresses: [ip(".12")], seenSecondsAgo: 45 * 60, reply: nil),
        ]
        let rows = DeviceRow.rows(for: devices, at: now)
        #expect(rows.map(\.isAway) == [false, false, true, true])
        // Where a device that is here shows how fast it answers, one that is away shows how long it has been gone.
        #expect(rows.map(\.answersIn) == ["12 ms", "No reply", "3 days", "45 minutes"])
        // Sorted by that column, those away run from the one gone the shortest time to the longest.
        #expect(rows.filter(\.isAway).sorted { $0.replyOrder < $1.replyOrder }.map(\.id) == ["out", "gone"])
        // A row made on its own, with no time to go by, knows nothing of away.
        #expect(DeviceRow(device(seenSecondsAgo: 3 * 86_400, reply: nil)).isAway == false)
    }

    @Test func theViewShowsWhoIsHereAndKeepsThoseAwayForWhenTheyAreAskedFor() {
        let devices = [
            device("here", addresses: [ip(".9")]), device("quiet", addresses: [ip(".10")], seenSecondsAgo: 600, reply: nil),
            device("gone", addresses: [ip(".11")], seenSecondsAgo: 3 * 86_400, reply: nil),
        ]
        let roster = Roster(DeviceRow.rows(for: devices, at: now))
        #expect(roster.here.map(\.id) == ["here", "quiet"])
        #expect(roster.away.map(\.id) == ["gone"])
        // By default the list and the desk hold only who is here.
        #expect(roster.listed(showingAway: false).map(\.id) == ["here", "quiet"])
        #expect(roster.onDesk(showingAway: false, picked: nil) == ["here", "quiet"])
        // Asked for, those away are listed alone, and stand on the desk beside everyone else.
        #expect(roster.listed(showingAway: true).map(\.id) == ["gone"])
        #expect(roster.onDesk(showingAway: true, picked: nil) == ["here", "quiet", "gone"])
        // A picked device keeps its machine, here or not. One the app no longer lists is not brought back.
        #expect(roster.onDesk(showingAway: false, picked: "gone") == ["here", "quiet", "gone"])
        #expect(roster.onDesk(showingAway: false, picked: "forgotten") == ["here", "quiet"])
    }

    @Test func rowsSortByAddressAsNumbersAndLeaveOutDevicesOffTheDesk() {
        let devices = [
            device("a", addresses: [ip(".100")]), device("b", addresses: [ip(".9")]), device("c", addresses: [ip(".10")]),
            device("gone", addresses: [ip(".5")], seenSecondsAgo: 15 * 86_400),
        ]
        #expect(DeviceRow.rows(for: devices, at: now).map(\.id) == ["b", "c", "a"])
    }
}

@Suite struct SummaryTests {
    @Test func aBrandTheOwnerGaveIsSaidToBeTheirs() {
        var camera = device(maker: "Reolink", kind: .camera)
        camera.userMaker = "Reolink"
        camera.partMaker = "Gaoshengda"
        let summary = DeviceSummary(camera, at: now)
        #expect(summary.headline == "A Reolink camera.")
        #expect(summary.radioNote == nil)
        #expect(summary.facts.contains { $0.label == "Maker" && $0.value == "Reolink (your choice)" })
        #expect(summary.because.first == "You said who made it.")
        // A maker the app worked out is not marked.
        let worked = DeviceSummary(device(maker: "Wyze", kind: .camera), at: now)
        #expect(worked.facts.contains { $0.label == "Maker" && $0.value == "Wyze" })
        #expect(!worked.because.contains("You said who made it."))
    }

    @Test func aRadioMakerIsSaidToBeTheChipNotTheBrand() {
        var camera = device(kind: .camera)
        camera.partMaker = "Gaoshengda"
        let summary = DeviceSummary(camera, at: now)
        #expect(summary.headline == "A camera.")
        #expect(summary.radioNote
            == "Its Wi-Fi chip is from Gaoshengda, which makes radios for other brands' products, so the name on the box is someone else's.")
        #expect(summary.facts.contains { $0.label == "Wi-Fi chip by" && $0.value == "Gaoshengda" })
        // A device whose brand is known has no need of it.
        var named = device(maker: "Wyze", kind: .camera)
        named.partMaker = "Espressif"
        #expect(DeviceSummary(named, at: now).radioNote == nil)
        // A kind that only its maker gives away is said to be a guess from that.
        let console = device(maker: "Nintendo", kind: .console, guess: true)
        #expect(DeviceSummary(console, at: now).headline == "Probably a Nintendo games console, going by who made it.")
    }

    @Test func theHeadlineSaysWhatItIsInPlainWords() {
        #expect(DeviceSummary(device(maker: "Sony", kind: .television, name: "Family room"), at: now).headline
            == "A Sony television. It goes by “Family room”.")
        #expect(DeviceSummary(device(maker: "Apple", kind: .setTopBox), at: now).headline == "An Apple TV.")
        #expect(DeviceSummary(device(maker: "Microsoft", kind: .console), at: now).headline == "An Xbox.")
        #expect(DeviceSummary(device(maker: "Sony", kind: .console), at: now).headline == "A PlayStation.")
        #expect(DeviceSummary(device(maker: "Nintendo", kind: .console), at: now).headline == "A Nintendo games console.")
        // With no maker the kind's own first letter decides between "a" and "an".
        #expect(DeviceSummary(device(kind: .oven), at: now).headline == "An oven.")
        #expect(DeviceSummary(device(kind: .camera), at: now).headline == "A camera.")
        #expect(DeviceSummary(device(kind: .phone, guess: true, ports: [62078]), at: now).headline.hasPrefix("Probably a phone"))
        #expect(DeviceSummary(device(maker: "Wyze"), at: now).headline == "A Wyze device that doesn't say what it is.")
        let host = Evidence(source: .bonjour, key: "host", value: "Sams-iPhone13-Pro-Max.local")
        #expect(DeviceSummary(device(evidence: [host], maker: "Apple", kind: .phone, guess: true), at: now).headline
            == "Probably an iPhone, going by its name.")
        #expect(DeviceSummary(device(maker: "Apple", kind: .tablet), at: now).headline == "An iPad.")
        #expect(DeviceSummary(device(maker: "Samsung", kind: .phone), at: now).headline == "A Samsung phone.")
        #expect(DeviceSummary(device(), at: now).headline == "A device that says nothing about itself.")
    }

    @Test func aChoiceTheUserMadeIsNotCalledAGuess() {
        let summary = DeviceSummary(device(maker: "Wyze", kind: .camera, guess: true, userKind: .bulb), at: now)
        #expect(summary.headline == "A Wyze light bulb.")
        #expect(summary.because.first == "You said what it is.")
    }

    @Test func theStatusSaysWhetherItAnswersAndWhenItWasLastSeen() {
        #expect(DeviceSummary(device(reply: 71.08), at: now).status == "Answering in 71 ms")
        #expect(DeviceSummary(device(reply: 0.2), at: now).status == "Answering in under 1 ms")
        #expect(DeviceSummary(device(seenSecondsAgo: 3 * 3600, reply: nil), at: now).status == "Not answering. Last seen 3 hours ago.")
        #expect(DeviceSummary(device(seenSecondsAgo: 50, reply: nil), at: now).status == "Not answering. Last seen just now.")
        #expect(DeviceSummary(device(seenSecondsAgo: 2 * 86_400, reply: nil), at: now).status == "Not answering. Last seen 2 days ago.")
    }

    @Test func howWeKnowComesFromTheEvidenceThatDecidedTheKind() {
        let evidence = [Evidence(source: .routerName, key: "name", value: "WYZE_CAM_OG.lan"), Evidence(source: .port, key: "open", value: "80")]
        let summary = DeviceSummary(device(evidence: evidence, maker: "Wyze", kind: .camera, guess: true), at: now)
        #expect(summary.because == ["The router knows it as “WYZE_CAM_OG.lan”."])
        #expect(summary.headline == "Probably a Wyze camera, going by its name.")
        #expect(summary.said.map(\.label) == ["routerName/name", "port/open"])
    }

    @Test func whatItOffersIsListedOnceInPlainWords() {
        let evidence = [
            Evidence(source: .bonjour, key: "type", value: "_airplay._tcp"), Evidence(source: .bonjour, key: "type", value: "_ssh._tcp"),
            Evidence(source: .bonjour, key: "type", value: "_companion-link._tcp"),
        ]
        let summary = DeviceSummary(device(evidence: evidence, ports: [22, 443, 5000]), at: now)
        #expect(summary.offers == [
            "AirPlay: play video or sound to it", "Remote login (SSH), with an account on it", "A web page at https://192.168.1.20",
        ])
        #expect(DeviceSummary(device(), at: now).offers.isEmpty)
    }

    @Test func factsListWhatIsKnown() {
        let summary = DeviceSummary(device(maker: "Sony", kind: .television, ports: [80, 8009]), at: now)
        #expect(summary.facts.map(\.label) == ["Address", "Maker", "Kind", "Open ports", "Hardware address"])
        #expect(summary.facts.first { $0.label == "Open ports" }?.value == "80, 8009")
        #expect(summary.facts.last?.value == "Hidden from apps by macOS")
    }
}
