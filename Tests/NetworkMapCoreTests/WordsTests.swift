import Foundation
import Testing
@testable import NetworkMapCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private func b(_ key: String, _ value: String) -> Evidence { Evidence(source: .bonjour, key: key, value: value) }
private func u(_ key: String, _ value: String) -> Evidence { Evidence(source: .upnp, key: key, value: value) }

private func device(
    _ id: String = "ip:192.168.1.20", evidence: [Evidence] = [], maker: String? = nil, kind: DeviceKind = .unknown,
    guess: Bool = false, name: String? = nil, model: String? = nil, userName: String? = nil, userKind: DeviceKind? = nil,
    reply: Double? = 12, ports: [Int] = [], seen: Date = now, address: String = "192.168.1.20"
) -> Device {
    Device(
        id: id, addresses: [IPv4(address)].compactMap { $0 }, evidence: evidence, maker: maker, kind: kind, kindIsGuess: guess,
        deviceName: name, model: model, userName: userName, userKind: userKind, firstSeen: now - 86_400, lastSeen: seen,
        lastReplyMs: reply, openPorts: ports)
}

private let television = device(
    evidence: [
        b("type", "_airplay._tcp"), b("type", "_spotify-connect._tcp"), b("text.srcvers", "377.40.00"),
        u("deviceType", "urn:schemas-upnp-org:device:MediaRenderer:1"), u("modelDescription", "Den OLED television"),
    ],
    maker: "Samsung", kind: .television, name: "Den TV", model: "QN65S90C", ports: [80])

@Suite struct BriefTests {
    @Test func aBriefListsWhatTheDeviceAnnouncedAndNothingAboutWhereOrHowFast() {
        let brief = DeviceBrief(television)
        #expect(brief.lines == [
            "What it is: television", "Maker: Samsung", "Model: QN65S90C", "Goes by: Den TV", "Described as: Den OLED television",
            "It offers: AirPlay: play video or sound to it", "It offers: Spotify Connect", "It offers: A web page of its own",
        ])
        // A version number says nothing about what the device is, and invites trivia.
        #expect(!brief.text.contains("377"))
        #expect(brief.knownKind == .television)
        #expect(brief.text.hasPrefix("1. What it is: television\n2. Maker: Samsung\n"))
        for banned in ["192.168", " ms", "Answering", "ip:"] { #expect(!brief.text.contains(banned), "\(banned)") }
    }

    @Test func whatTheRulesGuessedIsSaidAsAGuessAndAnUnknownIsSaidPlainly() {
        #expect(DeviceBrief(device(kind: .phone, guess: true, name: "Den phone")).lines.first == "What it is: probably a phone")
        #expect(DeviceBrief(device(name: "Den thing")).lines.first == "What it is: not known")
        #expect(DeviceBrief(device(name: "Den thing")).knownKind == .unknown)
        #expect(DeviceBrief(device(kind: .camera, userKind: .doorbell)).knownKind == .doorbell)
        let described = device(evidence: [u("deviceType", "urn:schemas-upnp-org:device:Basic:1")], userName: "Shed box")
        // The kind of UPnP device it says it is ("Basic", "MediaRenderer") is jargon, not a description.
        #expect(DeviceBrief(described).lines == ["What it is: not known", "Owner calls it: Shed box"])
    }

    @Test func theFingerprintFollowsTheEvidenceAndNothingElse() {
        let same = device(
            evidence: television.evidence, maker: "Samsung", kind: .television, name: "Den TV", model: "QN65S90C", reply: 240, ports: [80],
            seen: now - 600, address: "192.168.1.77")
        #expect(DeviceBrief(same).fingerprint == DeviceBrief(television).fingerprint)
        #expect(DeviceBrief(television).fingerprint.count == 16)
        var changed = television
        changed.model = "QN75S90C"
        #expect(DeviceBrief(changed).fingerprint != DeviceBrief(television).fingerprint)
    }

    @Test func aDeviceThatSaysNothingIsNotWorthAsking() {
        #expect(!DeviceBrief(device()).isWorthAsking)
        #expect(!DeviceBrief(device(maker: "Wyze")).isWorthAsking)
        #expect(!DeviceBrief(device(maker: "Wyze", kind: .camera)).isWorthAsking)
        // A name alone is no more than the app's own sentence already says, unless nothing has identified
        // the device: then a writer may recognise it from the name.
        #expect(DeviceBrief(device(name: "Porch thing")).isWorthAsking)
        #expect(!DeviceBrief(device(kind: .camera, name: "Porch cam")).isWorthAsking)
        #expect(!DeviceBrief(device(maker: "Wyze", kind: .camera, name: "Porch cam", userName: "Front door")).isWorthAsking)
        #expect(DeviceBrief(device(model: "DS223j")).isWorthAsking)
        #expect(DeviceBrief(device(evidence: [b("type", "_hap._tcp")])).isWorthAsking)
        #expect(DeviceBrief(device(evidence: [u("modelDescription", "Network storage")])).isWorthAsking)
    }
}

@Suite struct TellingCheckTests {
    private let brief = DeviceBrief(television)
    private func raw(_ sentences: String, kind: String? = nil, used: [Int] = [2, 3]) -> RawTelling {
        RawTelling(sentences: sentences, kind: kind, used: used)
    }

    @Test func aFaithfulAnswerIsKeptAsWritten() {
        let telling = TellingCheck.accept(raw("  A Samsung television that goes by Den TV. It takes AirPlay and Spotify Connect.\n"), for: brief, writer: "Test")
        #expect(telling?.sentences == "A Samsung television that goes by Den TV. It takes AirPlay and Spotify Connect.")
        #expect(telling?.writer == "Test")
        #expect(telling?.used == [2, 3])
        #expect(telling?.kind == nil)
    }

    @Test func aMakerOrANumberTheDeviceNeverAnnouncedIsRefused() {
        #expect(TellingCheck.accept(raw("A Sony television that goes by Den TV."), for: brief, writer: "Test") == nil)
        #expect(TellingCheck.accept(raw("A 65-inch Samsung television."), for: brief, writer: "Test") == nil)
        #expect(TellingCheck.accept(raw("A Samsung television from 2023."), for: brief, writer: "Test") == nil)
        // Its own model number, and everyday capitals, are fine.
        #expect(TellingCheck.accept(raw("A Samsung TV, model QN65S90C, on Wi-Fi."), for: brief, writer: "Test") != nil)
    }

    @Test func aJudgementAboutSpeedOrSafetyIsRefused() {
        #expect(TellingCheck.accept(raw("A Samsung television. It responds quickly."), for: brief, writer: "Test") == nil)
        #expect(TellingCheck.accept(raw("A Samsung television that is safe to use."), for: brief, writer: "Test") == nil)
        #expect(TellingCheck.accept(raw("A Samsung television. This device is secure."), for: brief, writer: "Test") == nil)
    }

    @Test func anAnswerThatOpensLikeAFormIsRefused() {
        // The app's own sentence starts with what the device is. One that starts "This device…" reads worse than that.
        for opener in ["This device can play video.", "The device is a television.", "It is a Samsung television.", "This is a Samsung television."] {
            #expect(TellingCheck.accept(raw(opener), for: brief, writer: "Test") == nil, "\(opener)")
        }
        #expect(TellingCheck.accept(raw("Den TV is a Samsung television."), for: brief, writer: "Test") != nil)
        // Straight to what you can do with it leaves out what it is (see theSentencesStartWithWhatTheDeviceIs).
        #expect(TellingCheck.accept(raw("You can play video to it with AirPlay."), for: brief, writer: "Test") == nil)
    }

    @Test func emptyOrRamblingAnswersAreRefusedOrCut() {
        #expect(TellingCheck.accept(raw("   "), for: brief, writer: "Test") == nil)
        #expect(TellingCheck.accept(raw(String(repeating: "A television. ", count: 30)), for: brief, writer: "Test") == nil)
        let three = TellingCheck.accept(raw("A Samsung television. It takes AirPlay. It also has a web page."), for: brief, writer: "Test")
        #expect(three?.sentences == "A Samsung television. It takes AirPlay.")
    }

    @Test func aKindIsOnlyTakenWhenTheRulesHaveNoneAndTheDevicesOwnWordsBackIt() {
        func accept(_ raw: RawTelling, for brief: DeviceBrief) -> Telling? { TellingCheck.accept(raw, for: brief, writer: "Test") }
        #expect(accept(raw("A Samsung television.", kind: "speaker"), for: brief)?.kind == nil)

        let sweeper = DeviceBrief(device(name: "sweepo vacuum a97", model: "S8"))
        #expect(accept(raw("A robot vacuum that goes by sweepo vacuum a97.", kind: "robot vacuum"), for: sweeper)?.kind == .vacuum)
        #expect(accept(raw("Goes by sweepo vacuum a97.", kind: "vacuum"), for: sweeper)?.kind == .vacuum)
        let described = DeviceBrief(device(evidence: [u("modelDescription", "Network Storage Drive")], model: "DS223j"))
        #expect(accept(raw("A storage drive, model DS223j.", kind: "storage drive"), for: described)?.kind == .storage)

        // Nothing the device said backs these. The kind is dropped, and words that repeat it are not shown.
        let box = DeviceBrief(device(maker: "Synology", name: "Den box", model: "DS223j"))
        let kept = accept(raw("A Synology box that goes by Den box.", kind: "storage drive"), for: box)
        #expect(kept != nil && kept?.kind == nil)
        #expect(accept(raw("Goes by Den box. It is a smart home hub.", kind: "smart home hub"), for: box) == nil)
        #expect(accept(raw("Goes by Den box. It is a smart home hub.", kind: "not known"), for: box) == nil)
        #expect(accept(raw("Goes by Den box. It is a router.", kind: nil), for: box) == nil)
        // "robot4" is not the word "robot", and "robot" alone would not make it a vacuum.
        let litter = DeviceBrief(device(name: "litter robot4", model: "LR4"))
        #expect(accept(raw("Goes by litter robot4.", kind: "robot vacuum"), for: litter)?.kind == nil)

        for nonsense in ["spaceship", "not known", "unknown", ""] {
            #expect(accept(raw("A Synology box.", kind: nonsense), for: box)?.kind == nil, "\(nonsense)")
        }
        // A device the rules did identify may be called what it is, and nothing else.
        #expect(accept(raw("A Samsung television. It is a television."), for: brief) != nil)
        #expect(accept(raw("A Samsung television. It is not a router."), for: brief) == nil)
    }

    /// A television that also takes Google Cast and shares files: more for a writer to run away with.
    private var busy: DeviceBrief {
        DeviceBrief(device(
            evidence: [b("type", "_airplay._tcp"), b("type", "_googlecast._tcp"), b("type", "_smb._tcp")], maker: "Samsung",
            kind: .television, name: "Den TV", model: "QN65S90C"))
    }

    @Test func everyWordHasToComeFromTheFactsOrBePlainGlue() {
        func accept(_ sentences: String, for brief: DeviceBrief) -> Telling? { TellingCheck.accept(raw(sentences), for: brief, writer: "Test") }
        // Rewording the facts is the job.
        #expect(accept("A Samsung television that goes by Den TV. It takes AirPlay and Google Cast.", for: busy) != nil)
        #expect(accept("Den TV is a Samsung TV. You can send video or sound to it using Google Cast, and it shares files with an account on it.", for: busy) != nil)
        #expect(accept("A Samsung television called Den TV, model QN65S90C. It lets you play videos to it with AirPlay.", for: busy) != nil)
        // Another kind of thing, a thing it does, a judgement, a size, a count: none of them were said.
        for invented in [
            "A Samsung soundbar that goes by Den TV.",
            "A Samsung television that records what you say and sends it to the cloud.",
            "A Samsung television that is outdated, insecure and should be replaced.",
            "A Samsung television with a 65 inch screen and 90 watt speakers.",
            "A Samsung television with four cameras.",
            "A Samsung television with a Ring doorbell built in.",
            "A samsung television that works like an iphone.",
        ] {
            #expect(accept(invented, for: busy) == nil, "\(invented)")
        }
    }

    @Test func whatADeviceOffersIsSomethingTheOwnerDoesWithIt() {
        func accept(_ sentences: String) -> Telling? { TellingCheck.accept(raw(sentences), for: busy, writer: "Test") }
        // "Send video or sound to it": the television is the one receiving. Turned round, the sentence says the opposite.
        #expect(accept("Den TV is a Samsung television. Den TV can send video or sound using Google Cast.") == nil)
        #expect(accept("A Samsung television that can send video using Google Cast.") == nil)
        #expect(accept("Den TV can play video or sound to it using AirPlay.") == nil)
        // "you" in the sentence before does not carry over.
        #expect(accept("A Samsung television you can play video to using AirPlay. Den TV can send video using Google Cast.") == nil)
        // The owner doing it is the fact.
        #expect(accept("A Samsung television called Den TV. You can send video or sound to it using Google Cast.") != nil)
        #expect(accept("Den TV is a Samsung television that lets you play video or sound to it using AirPlay.") != nil)
        // Said of the device without the owner's verb, it is still true.
        #expect(accept("A Samsung television that takes AirPlay and Google Cast.") != nil)
    }

    @Test func theSentencesStartWithWhatTheDeviceIs() {
        func accept(_ sentences: String) -> Telling? { TellingCheck.accept(raw(sentences), for: busy, writer: "Test") }
        // These take the place of the app's own sentence, which says what the device is. Only what you can do with it is less.
        #expect(accept("You can play video or sound to it using AirPlay. You can send video to it using Google Cast.") == nil)
        #expect(accept("You can send video or sound to it using Google Cast.") == nil)
        #expect(accept("A Samsung television called Den TV. You can send video or sound to it using Google Cast.") != nil)
    }

    @Test func aBrandTheDeviceOnlyMentionsIsNotWornAsItsMaker() {
        func accept(_ sentences: String) -> Telling? { TellingCheck.accept(raw(sentences), for: busy, writer: "Test") }
        // "Google Cast" is something it offers. That does not make it a Google television.
        #expect(accept("A Google television that goes by Den TV.") == nil)
        #expect(accept("A Samsung television made by Google.") == nil)
        #expect(accept("A Samsung television that takes Google Cast.") != nil)
    }

    @Test func anUnidentifiedDeviceIsNotCalledAnythingByAnotherName() {
        let unknown = DeviceBrief(device(evidence: [b("type", "_airplay._tcp")], name: "Living Room"))
        func accept(_ sentences: String) -> Telling? { TellingCheck.accept(raw(sentences), for: unknown, writer: "Test") }
        #expect(accept("Living Room takes AirPlay: you can play video or sound to it.") != nil)
        for invented in [
            "A TV that goes by Living Room.", "A computer that goes by Living Room.", "A Mac that goes by Living Room.",
            "An unrecognised device that could be an intruder on your network.",
        ] {
            #expect(accept(invented) == nil, "\(invented)")
        }
    }

    @Test func aDeviceTheRulesOnlyGuessedAtKeepsTheAppsOwnSentence() {
        // "Probably a camera, going by an open port" must not become "A camera…" in a writer's mouth.
        let guessed = DeviceBrief(device(kind: .camera, guess: true, name: "closet", ports: [554, 80]))
        #expect(TellingCheck.accept(raw("A camera that goes by closet. It offers a video stream."), for: guessed, writer: "Test") == nil)
        #expect(!guessed.isWorthAsking)
        // The owner saying what it is settles it.
        let settled = DeviceBrief(device(kind: .camera, guess: true, name: "closet", userKind: .camera, ports: [554, 80]))
        #expect(TellingCheck.accept(raw("A camera that goes by closet. It offers a video stream."), for: settled, writer: "Test") != nil)
        #expect(settled.isWorthAsking)
    }

    @Test func aWriterMayRecogniseAnUnidentifiedDeviceFromItsNameIfItPointsAtTheWords() {
        func accept(_ sentences: String, _ kind: String?, because: String?, for brief: DeviceBrief) -> Telling? {
            TellingCheck.accept(RawTelling(sentences: sentences, kind: kind, used: [2], because: because), for: brief, writer: "Test")
        }
        let dispenser = DeviceBrief(device(name: "kibble dispenser 2"))
        let fed = accept("A pet feeder that goes by kibble dispenser 2.", "pet feeder", because: " kibble dispenser ", for: dispenser)
        #expect(fed?.kind == .petFeeder)
        // A guess is worded by the app ("Probably a pet feeder"), so the writer's own sentences are not kept.
        #expect(fed?.sentences == "")
        #expect(fed?.because == "kibble dispenser")
        // The words it points at have to be the device's own, and more than a number.
        for because in [nil, "", "   ", "cat food", "2", "the name"] {
            #expect(accept("A pet feeder that goes by kibble dispenser 2.", "pet feeder", because: because, for: dispenser) == nil, "\(because ?? "nil")")
        }
        // A kind the name itself spells out needs no pointing.
        let litter = DeviceBrief(device(name: "litter robot4"))
        let boxed = accept("A litter box that goes by litter robot4.", "litter box", because: nil, for: litter)
        #expect(boxed?.kind == .litterBox && boxed?.because == nil)
        // What a name cannot show (a hub, a router, a sensor, a storage drive) is never taken on a writer's word.
        let living = DeviceBrief(device(name: "living"))
        for kind in ["smart home hub", "router", "sensor", "storage drive"] {
            #expect(accept("Goes by living. It is a \(kind).", kind, because: "living", for: living) == nil, "\(kind)")
        }
        // With nothing recognised, a bare name gets no sentences: the app's own wording already says as much.
        #expect(accept("Goes by living. What it is is not known.", "not known", because: nil, for: living) == nil)
        #expect(accept("Goes by living.", nil, because: "living", for: living) == nil)
    }

    @Test func aGuessIsJudgedOnItsOwnEvidenceNotOnItsSentences() {
        // The sentences of a guess are not shown, so nothing in them (the verb "watch", a price, nothing at all)
        // can cost the device a guess its name supports.
        let stick = DeviceBrief(device(name: "glowtv stick 4k"))
        for sentences in ["The owner can use it to watch content.", "", "A great little box worth 99 dollars."] {
            let told = TellingCheck.accept(
                RawTelling(sentences: sentences, kind: "streaming box", used: [], because: "glowtv stick"), for: stick, writer: "Test")
            #expect(told?.kind == .setTopBox && told?.sentences == "", "\(sentences)")
        }
    }

    @Test func onlyRealLineNumbersAreKept() {
        let three = DeviceBrief(device(maker: "Synology", kind: .storage, name: "Den box"))
        #expect(three.lines == ["What it is: storage drive", "Maker: Synology", "Goes by: Den box"])
        #expect(TellingCheck.accept(raw("A Synology box.", used: [0, 2, 9, 2]), for: three, writer: "Test")?.used == [2])
    }
}

@Suite struct WriterPromptTests {
    @Test func theQuestionCarriesTheBriefAndTheKindsToChooseFrom() {
        let question = WriterPrompt.question(DeviceBrief(television))
        for line in DeviceBrief(television).lines { #expect(question.contains(line), "\(line)") }
        for kind in DeviceKind.choices { #expect(WriterPrompt.instructions.contains(kind.noun), "\(kind.noun)") }
        #expect(WriterPrompt.instructions.contains("not known"))
    }

    @Test func anAnswerIsReadFromJSONHoweverItIsWrapped() {
        let plain = #"{"sentences": "A Samsung television.", "kind": "television", "used": [1, 2]}"#
        let expected = RawTelling(sentences: "A Samsung television.", kind: "television", used: [1, 2])
        #expect(WriterPrompt.parse(plain) == expected)
        #expect(WriterPrompt.parse("```json\n\(plain)\n```") == expected)
        #expect(WriterPrompt.parse("Here you go:\n\(plain)\nHope that helps.") == expected)
        #expect(WriterPrompt.parse(#"{"sentences": "A box."}"#) == RawTelling(sentences: "A box.", kind: nil, used: []))
        #expect(WriterPrompt.parse(#"{"sentences": "A feeder.", "kind": "pet feeder", "used": [2], "because": "kibble"}"#)
            == RawTelling(sentences: "A feeder.", kind: "pet feeder", used: [2], because: "kibble"))
        #expect(WriterPrompt.parse(#"{"sentences": "A box.", "because": 4}"#) == RawTelling(sentences: "A box.", kind: nil, used: []))
        #expect(WriterPrompt.parse(#"{"sentences": "A box.", "kind": null, "used": ["1", 2]}"#) == RawTelling(sentences: "A box.", kind: nil, used: [2]))
        #expect(WriterPrompt.parse("A Samsung television.") == nil)
        #expect(WriterPrompt.parse(#"{"kind": "television"}"#) == nil)
        #expect(WriterPrompt.parse("") == nil)
    }
}

/// A writer that answers from a closure and remembers what it was asked.
private final class FakeWriter: DeviceWriter, @unchecked Sendable {
    let id: String
    let label = "Fake"
    private let lock = NSLock()
    private var names: [String] = []
    private let answer: @Sendable (DeviceBrief) throws -> RawTelling

    init(_ id: String = "fake", answer: @escaping @Sendable (DeviceBrief) throws -> RawTelling = { _ in RawTelling(sentences: "A camera.") }) {
        self.id = id
        self.answer = answer
    }

    /// The names of the devices asked about, in the order they were asked.
    var asked: [String] { lock.withLock { names } }

    func tell(_ brief: DeviceBrief) async throws -> RawTelling {
        let name = brief.lines.first { $0.hasPrefix("Goes by: ") }?.dropFirst("Goes by: ".count)
        lock.withLock { names.append(String(name ?? "?")) }
        return try answer(brief)
    }
}

private struct Offline: Error {}
/// Counts calls from wherever they come.
private final class Tally: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func next() -> Int { lock.withLock { count += 1; return count } }
}
private func named(_ name: String, last: Int, kind: DeviceKind = .camera) -> Device {
    device("ip:192.168.1.\(last)", kind: kind, name: name, model: "C\(last)", address: "192.168.1.\(last)")
}

@Suite struct NarratorTests {
    private let porch = named("Porch", last: 2)
    private let den = named("Den", last: 3)
    private let shed = named("Shed", last: 4)

    @Test func thePickedDeviceIsDescribedFirstAndTheAnswersComeBackByDevice() async {
        let writer = FakeWriter { brief in RawTelling(sentences: "A camera.", used: [1]) }
        let narrator = Narrator()
        await narrator.use(writer)
        await narrator.describe([porch, den, shed], first: shed.id, remember: false)
        await narrator.settle()
        #expect(writer.asked == ["Shed", "Porch", "Den"])
        let shown = await narrator.shown
        #expect(shown.keys.sorted() == [porch.id, den.id, shed.id].sorted())
        #expect(shown[den.id] == Telling(sentences: "A camera.", kind: nil, used: [1], writer: "Fake"))
    }

    @Test func aDeviceWithNothingToDescribeIsNeverSentToTheModel() async {
        let writer = FakeWriter()
        let narrator = Narrator()
        await narrator.use(writer)
        await narrator.describe([device("ip:192.168.1.9", maker: "Wyze"), device("ip:192.168.1.10"), porch], first: nil, remember: false)
        await narrator.settle()
        #expect(writer.asked == ["Porch"])
    }

    @Test func nothingIsAskedTwiceForTheSameEvidence() async {
        let writer = FakeWriter()
        let narrator = Narrator()
        await narrator.use(writer)
        await narrator.describe([porch, den], first: nil, remember: false)
        await narrator.settle()
        var later = porch
        later.lastReplyMs = 300
        later.lastSeen = now + 60
        await narrator.describe([later, den], first: den.id, remember: false)
        await narrator.settle()
        #expect(writer.asked == ["Porch", "Den"])
    }

    @Test func anAnswerThatInventsThingsIsNotShownAndNotAskedForAgain() async {
        let writer = FakeWriter { _ in RawTelling(sentences: "A Sony camera from 2019.") }
        let narrator = Narrator()
        await narrator.use(writer)
        await narrator.describe([porch], first: nil, remember: false)
        await narrator.settle()
        await narrator.describe([porch], first: nil, remember: false)
        await narrator.settle()
        #expect(writer.asked == ["Porch"])
        #expect(await narrator.shown.isEmpty)
    }

    @Test func newEvidenceIsDescribedAfreshAndADeviceThatLeftIsDropped() async {
        let writer = FakeWriter()
        let narrator = Narrator()
        await narrator.use(writer)
        await narrator.describe([porch, den], first: nil, remember: false)
        await narrator.settle()
        var renamed = porch
        renamed.deviceName = "Front door"
        await narrator.describe([renamed], first: nil, remember: false)
        #expect(await narrator.shown[porch.id] == nil, "the old description goes as soon as the evidence changes")
        await narrator.settle()
        #expect(writer.asked == ["Porch", "Den", "Front door"])
        #expect(await narrator.shown.keys.sorted() == [porch.id])
    }

    @Test func changingTheWriterClearsWhatIsShownAndAsksTheNewOne() async {
        let first = FakeWriter("one")
        let second = FakeWriter("two") { _ in RawTelling(sentences: "A camera called Porch.") }
        let narrator = Narrator()
        await narrator.use(first)
        await narrator.describe([porch], first: nil, remember: false)
        await narrator.settle()
        await narrator.use(second)
        await narrator.settle()
        #expect(second.asked == ["Porch"])
        #expect(await narrator.shown[porch.id]?.sentences == "A camera called Porch.")
        await narrator.use(nil)
        #expect(await narrator.shown.isEmpty)
    }

    @Test func aWriterThatFailsLeavesTheTemplateAndStopsBeingAskedAfterThreeInARow() async {
        let writer = FakeWriter { _ in throw Offline() }
        let narrator = Narrator()
        await narrator.use(writer)
        let many = (2...8).map { named("Device \($0)", last: $0) }
        await narrator.describe(many, first: nil, remember: false)
        await narrator.settle()
        #expect(writer.asked.count == 3)
        #expect(await narrator.isStalled)
        #expect(await narrator.shown.isEmpty)
        // More news from the network does not start it up again; choosing a writer does.
        await narrator.describe(many, first: nil, remember: false)
        await narrator.settle()
        #expect(writer.asked.count == 3)
        await narrator.use(FakeWriter("working"))
        await narrator.settle()
        #expect(await !narrator.isStalled)
        #expect(await narrator.shown.count == many.count)
    }

    @Test func whatWasWrittenBeforeStillShowsWhenTheWriterStopsAnswering() async {
        // The model server is not running yet: what it wrote last time is on file, and that still shows.
        let cache = TellingCache(file: nil)
        let devices = (2..<10).map { named("Thing \($0)", last: $0) }
        let kept = Telling(sentences: "A camera.", kind: nil, used: [1], writer: "Fake")
        for device in devices.suffix(5) {
            await cache.keep(kept, writer: "fake#\(WriterPrompt.stamp)", fingerprint: DeviceBrief(device).fingerprint, onDisk: false)
        }
        let writer = FakeWriter { _ in throw Offline() }
        let narrator = Narrator(cache: cache)
        await narrator.use(writer)
        await narrator.describe(devices, first: nil, remember: false)
        await narrator.settle()
        #expect(await narrator.isStalled)
        #expect(writer.asked.count == 3)
        #expect(await narrator.shown.count == 5)
        // And at the next look too.
        await narrator.describe(devices, first: nil, remember: false)
        await narrator.settle()
        #expect(writer.asked.count == 3)
        #expect(await narrator.shown.count == 5)
    }

    @Test func aDeviceWhoseAnswerDidNotArriveIsAskedAboutAgainAtTheNextLookButNotForEver() async {
        let tally = Tally()
        let writer = FakeWriter { _ in
            if tally.next() == 1 { throw Offline() }
            return RawTelling(sentences: "A camera.")
        }
        let narrator = Narrator()
        await narrator.use(writer)
        await narrator.describe([porch], first: nil, remember: false)
        await narrator.settle()
        #expect(await narrator.shown.isEmpty)
        await narrator.describe([porch], first: nil, remember: false)
        await narrator.settle()
        #expect(writer.asked == ["Porch", "Porch"])
        #expect(await narrator.shown[porch.id]?.sentences == "A camera.")

        // A device the writer cannot manage is tried twice, then left with the app's own words; the others go on.
        let stubborn = FakeWriter { brief in
            if brief.lines.contains("Goes by: Porch") { throw Offline() }
            return RawTelling(sentences: "A camera.")
        }
        let second = Narrator()
        await second.use(stubborn)
        for _ in 0..<4 {
            await second.describe([porch, den], first: nil, remember: false)
            await second.settle()
        }
        #expect(stubborn.asked == ["Porch", "Den", "Porch"])
        #expect(await !second.isStalled)
        #expect(await second.shown.keys.sorted() == [den.id])
    }

    @Test func oneFailureAmongAnswersDoesNotStopTheRest() async {
        let writer = FakeWriter { brief in
            if brief.lines.contains("Goes by: Den") { throw Offline() }
            return RawTelling(sentences: "A camera.")
        }
        let narrator = Narrator()
        await narrator.use(writer)
        await narrator.describe([porch, den, shed], first: nil, remember: false)
        await narrator.settle()
        #expect(writer.asked == ["Porch", "Den", "Shed"])
        #expect(await narrator.shown.keys.sorted() == [porch.id, shed.id].sorted())
        #expect(await !narrator.isStalled)
    }

    @Test func everyChangeIsSentToWhoeverIsListening() async {
        let narrator = Narrator()
        await narrator.use(FakeWriter())
        await narrator.describe([porch], first: nil, remember: false)
        await narrator.settle()
        var last: [String: Telling] = [:]
        for await map in narrator.tellings {
            last = map
            if !map.isEmpty { break }
        }
        #expect(last[porch.id]?.sentences == "A camera.")
    }
}

@Suite struct TellingCacheTests {
    private let telling = Telling(sentences: "A camera.", kind: nil, used: [1], writer: "Fake")
    private func scratch() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "words-\(UUID().uuidString)").appending(path: "words.json")
    }

    @Test func aKeptAnswerIsThereNextTimeAndOneNotMeantForDiskIsNot() async {
        let file = scratch()
        let cache = TellingCache(file: file)
        #expect(await cache.telling(writer: "fake", fingerprint: "aaaa") == .never)
        await cache.keep(telling, writer: "fake", fingerprint: "aaaa", onDisk: true)
        await cache.keep(telling, writer: "fake", fingerprint: "bbbb", onDisk: false)
        await cache.keep(nil, writer: "fake", fingerprint: "cccc", onDisk: true)
        await cache.keep(nil, writer: "fake", fingerprint: "dddd", onDisk: false)
        #expect(await cache.telling(writer: "fake", fingerprint: "aaaa") == .kept(telling))
        #expect(await cache.telling(writer: "fake", fingerprint: "bbbb") == .kept(telling))
        #expect(await cache.telling(writer: "fake", fingerprint: "cccc") == .refused)
        #expect(await cache.telling(writer: "other", fingerprint: "aaaa") == .never)

        let reopened = TellingCache(file: file)
        #expect(await reopened.telling(writer: "fake", fingerprint: "aaaa") == .kept(telling))
        #expect(await reopened.telling(writer: "fake", fingerprint: "bbbb") == .never)
        // An answer the check turned away would be turned away again: asking at every launch only keeps the model busy.
        #expect(await reopened.telling(writer: "fake", fingerprint: "cccc") == .refused)
        #expect(await reopened.telling(writer: "fake", fingerprint: "dddd") == .never)
        // A later answer that passes replaces the refusal.
        await reopened.keep(telling, writer: "fake", fingerprint: "cccc", onDisk: true)
        #expect(await TellingCache(file: file).telling(writer: "fake", fingerprint: "cccc") == .kept(telling))
    }

    @Test func aBrokenFileReadsAsEmptyAndIsReplaced() async throws {
        let file = scratch()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        let cache = TellingCache(file: file)
        #expect(await cache.telling(writer: "fake", fingerprint: "aaaa") == .never)
        await cache.keep(telling, writer: "fake", fingerprint: "aaaa", onDisk: true)
        #expect(await TellingCache(file: file).telling(writer: "fake", fingerprint: "aaaa") == .kept(telling))
    }

    @Test func theFileKeepsOnlyTheNewestAnswers() async {
        let file = scratch()
        let cache = TellingCache(file: file, most: 3)
        for index in 1...5 { await cache.keep(telling, writer: "fake", fingerprint: "f\(index)", onDisk: true) }
        let reopened = TellingCache(file: file, most: 3)
        #expect(await reopened.telling(writer: "fake", fingerprint: "f1") == .never)
        #expect(await reopened.telling(writer: "fake", fingerprint: "f2") == .never)
        #expect(await reopened.telling(writer: "fake", fingerprint: "f5") == .kept(telling))
    }

    @Test func aSecondNarratorOnTheSameCacheDoesNotAskAgain() async {
        let cache = TellingCache(file: nil)
        let writer = FakeWriter()
        let first = Narrator(cache: cache)
        await first.use(writer)
        await first.describe([named("Porch", last: 2)], first: nil, remember: true)
        await first.settle()
        let second = Narrator(cache: cache)
        await second.use(writer)
        await second.describe([named("Porch", last: 2)], first: nil, remember: true)
        await second.settle()
        #expect(writer.asked == ["Porch"])
        #expect(await second.shown.count == 1)
    }

    @Test func changedInstructionsAskAgainInsteadOfShowingWhatTheOldOnesGot() async {
        let cache = TellingCache(file: nil)
        let writer = FakeWriter()
        let porch = named("Porch", last: 2)
        for stamp in ["one", "one", "two"] {
            let narrator = Narrator(cache: cache, stamp: stamp)
            await narrator.use(writer)
            await narrator.describe([porch], first: nil, remember: true)
            await narrator.settle()
        }
        #expect(writer.asked == ["Porch", "Porch"])
        #expect(WriterPrompt.stamp.count == 16)
    }
}

@Suite struct DressTests {
    @Test func anUnidentifiedDeviceTakesTheModelsKindAsAGuessAndNothingElseChanges() {
        let box = device("ip:192.168.1.5", maker: "Synology", name: "Den box", model: "DS223j")
        let camera = named("Porch", last: 2)
        let chosen = device("ip:192.168.1.6", name: "Attic", userKind: .sensor)
        let guess = Telling(sentences: "A storage box.", kind: .storage, used: [], writer: "Fake")
        let dressed = Telling.dress([box, camera, chosen], with: [box.id: guess, camera.id: guess, chosen.id: guess])
        #expect(dressed[0].kind == .storage && dressed[0].kindIsGuess)
        #expect(dressed[1] == camera)
        #expect(dressed[2] == chosen)
        #expect(Telling.dress([box], with: [box.id: Telling(sentences: "A box.", kind: nil, used: [], writer: "Fake")]) == [box])
        #expect(Telling.dress([box], with: [:]) == [box])
    }
}

@Suite struct AppleModelStatusTests {
    @Test func everyStateHasASentenceAndOnlyOneMeansReady() {
        let all: [AppleModelStatus] = [.ready, .turnedOff, .notEligible, .downloading, .wrongLanguage, .missing]
        for status in all { #expect(status.sentence.count > 20, "\(status)") }
        #expect(Set(all.map(\.sentence)).count == all.count)
        #expect(all.filter(\.isReady) == [.ready])
        #expect(all.contains(AppleModelStatus.current))
        #expect(AppleWriter().id == "apple")
    }
}

@Suite struct ModelServerAddressTests {
    @Test func addressesOnThisMacOrThisNetworkAreAcceptedAndTidied() {
        let accepted = [
            "localhost:11434": "http://localhost:11434",
            "http://127.0.0.1:1234": "http://127.0.0.1:1234",
            "http://192.168.1.20:11434/v1": "http://192.168.1.20:11434",
            " studio.local:11434/ ": "http://studio.local:11434",
            "10.0.0.5:8080": "http://10.0.0.5:8080",
            "HTTP://LocalHost:11434/v1/": "http://localhost:11434",
            "https://192.168.1.20:8443": "https://192.168.1.20:8443",
            "172.20.3.4": "http://172.20.3.4",
        ]
        for (text, base) in accepted { #expect(ModelServerAddress(text)?.base.absoluteString == base, "\(text)") }
    }

    @Test func anythingThatCouldLeaveThisNetworkIsRefused() {
        let refused = [
            "https://api.example.com", "ftp://localhost", "http://user@localhost", "http://user:secret@127.0.0.1:1234",
            "8.8.8.8:11434", "example.com:11434", "studio:11434", "100.84.1.2:11434", "172.32.0.1:80", "", "   ", "http://",
            "localhost:11434/v1/chat?x=1", "localhost:11434/elsewhere", "http://192.168.1.20.example.com:11434",
            "http://evil.local.example.com", "http://local", "localhost:99999", "localhost:0", "http://localhost:11434#x",
        ]
        for text in refused { #expect(ModelServerAddress(text) == nil, "\(text)") }
    }
}

@Suite struct WriterChoiceTests {
    /// A settings store of its own, emptied afterwards.
    private func scratch(_ body: (UserDefaults) -> Void) {
        let name = "writer-choice-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        body(defaults)
    }

    @Test func appleIsTheChoiceUntilAnotherIsMade() {
        scratch { #expect(WriterChoice.load(from: $0) == .apple) }
    }

    @Test func eachChoiceSurvivesBeingSaved() {
        for choice in [WriterChoice.apple, .none, .server(address: "localhost:11434", model: "small-model:7b")] {
            scratch { defaults in
                choice.save(to: defaults)
                #expect(WriterChoice.load(from: defaults) == choice)
            }
        }
    }

    @Test func aServerChoiceThatCannotBeUsedLoadsAsNone() {
        // No model picked, or an address that is not on this Mac or this network (a settings file can be edited by hand).
        for (address, model) in [("localhost:11434", ""), ("localhost:11434", "   "), ("example.com", "m"), ("8.8.8.8:11434", "m"), ("", "m")] {
            scratch { defaults in
                WriterChoice.server(address: address, model: model).save(to: defaults)
                #expect(WriterChoice.load(from: defaults) == WriterChoice.none, "\(address) \(model)")
            }
        }
    }

    @Test func aServerElsewhereHasToBeInsideTheNetworkThisMacIsOn() {
        let home = Subnet(own: IPv4("192.168.1.200")!, router: IPv4("192.168.1.1"), prefixLength: 24)
        func within(_ text: String, _ subnet: Subnet?) -> Bool? { ModelServerAddress(text).map { $0.isWithin(subnet) } }
        #expect(within("localhost:11434", nil) == true)
        #expect(within("127.0.0.1:11434", home) == true)
        #expect(within("192.168.1.20:11434", home) == true)
        // Private, but somewhere else: through a VPN or a router upstream the facts would leave this network.
        #expect(within("10.8.0.1:11434", home) == false)
        #expect(within("192.168.2.5", home) == false)
        #expect(within("192.168.1.20", nil) == false)
        // A name only this network answers for cannot be placed by address: the network it was chosen on vouches for it.
        #expect(within("studio.local:11434", home) == true)
        #expect(ModelServerAddress("localhost")?.isOnThisMac == true)
        #expect(ModelServerAddress("127.0.0.1:11434")?.isOnThisMac == true)
        #expect(ModelServerAddress("192.168.1.20")?.isOnThisMac == false)
        #expect(ModelServerAddress("studio.local")?.isOnThisMac == false)
    }

    @Test func aServerElsewhereIsOnlyUsedOnTheNetworkItWasChosenOn() {
        let numbering = Subnet(own: IPv4("192.168.1.200")!, router: IPv4("192.168.1.1"), prefixLength: 24)
        let home = WriterPlace(network: "upnp:home", subnet: numbering)
        // A café that numbers its network the same way is another network, with something else at that address.
        let cafe = WriterPlace(network: "upnp:cafe", subnet: numbering)
        let choice = WriterChoice.server(address: "192.168.1.20:11434", model: "m")
        scratch { defaults in
            choice.save(to: defaults, chosenOn: "upnp:home")
            #expect(WriterChoice.load(from: defaults) == choice)
            let chosenOn = WriterChoice.chosenOn(in: defaults)
            #expect(chosenOn == "upnp:home")
            #expect(choice.writer(appleIsReady: false, here: home, chosenOn: chosenOn) != nil)
            #expect(choice.writer(appleIsReady: false, here: cafe, chosenOn: chosenOn) == nil)
            #expect(choice.writer(appleIsReady: false, here: WriterPlace(network: nil, subnet: numbering), chosenOn: chosenOn) == nil)
            let moved = Subnet(own: IPv4("10.0.0.7")!, router: IPv4("10.0.0.1"), prefixLength: 24)
            #expect(choice.writer(appleIsReady: false, here: WriterPlace(network: "upnp:home", subnet: moved), chosenOn: chosenOn) == nil)
            #expect(choice.writer(appleIsReady: false) == nil)
            // Choosing something else forgets where.
            WriterChoice.apple.save(to: defaults)
            #expect(WriterChoice.chosenOn(in: defaults) == nil)
        }
        // Chosen on a network that does not name itself, it cannot be told from any other: not used.
        #expect(choice.writer(appleIsReady: false, here: home, chosenOn: nil) == nil)
        // One on this Mac goes wherever the Mac goes.
        let local = WriterChoice.server(address: "localhost:11434", model: "m")
        #expect(local.writer(appleIsReady: false, here: cafe, chosenOn: nil) != nil)
        #expect(local.writer(appleIsReady: false) != nil)
    }

    @Test func aChoiceBecomesItsWriter() {
        #expect(WriterChoice.none.writer(appleIsReady: true) == nil)
        #expect(WriterChoice.apple.writer(appleIsReady: true)?.id == "apple")
        // Apple's model switched off or still downloading: the app's own wording, not an error.
        #expect(WriterChoice.apple.writer(appleIsReady: false) == nil)
        let server = WriterChoice.server(address: "http://localhost:11434/v1", model: "small-model:7b").writer(appleIsReady: false)
        #expect(server?.id == "server:http://localhost:11434|small-model:7b")
        #expect(server?.label == "small-model:7b")
        #expect(WriterChoice.server(address: "example.com", model: "m").writer(appleIsReady: true) == nil)
    }
}
