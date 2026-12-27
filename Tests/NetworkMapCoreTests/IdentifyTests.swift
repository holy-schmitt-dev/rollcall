import Foundation
import Testing
@testable import NetworkMapCore

private func b(_ key: String, _ value: String) -> Evidence { Evidence(source: .bonjour, key: key, value: value) }
private func u(_ key: String, _ value: String) -> Evidence { Evidence(source: .upnp, key: key, value: value) }
private func r(_ value: String) -> Evidence { Evidence(source: .routerName, key: "name", value: value) }
private func p(_ value: String) -> Evidence { Evidence(source: .port, key: "open", value: value) }

@Suite struct KindRulesTests {
    static let stated: [(String, [Evidence], DeviceKind)] = [
        ("ipp", [b("type", "_ipp._tcp")], .printer),
        ("printer", [b("type", "_printer._tcp")], .printer),
        ("sonos", [b("type", "_sonos._tcp")], .speaker),
        ("spotify", [b("type", "_spotify-connect._tcp")], .speaker),
        ("gateway", [u("deviceType", "urn:schemas-upnp-org:device:InternetGatewayDevice:1")], .router),
        ("cast renderer", [u("deviceType", "urn:schemas-upnp-org:device:MediaRenderer:1"), b("type", "_googlecast._tcp")], .television),
        ("apple tv", [b("type", "_airplay._tcp"), b("text.model", "AppleTV14,1")], .setTopBox),
        ("macbook", [b("type", "_airplay._tcp"), b("text.model", "MacBookPro18,3")], .laptop),
        ("homepod", [b("type", "_airplay._tcp"), b("text.model", "AudioAccessory5,1")], .speaker),
    ]

    static let homeKit: [(String, DeviceKind)] = [
        ("5", .bulb), ("7", .plug), ("8", .lightSwitch), ("9", .thermostat), ("10", .sensor), ("4", .garage),
        ("17", .camera), ("18", .doorbell), ("31", .television), ("26", .speaker), ("2", .hub),
    ]

    static let homeConnect: [(String, DeviceKind)] = [
        ("Oven", .oven), ("FridgeFreezer", .fridge), ("Dishwasher", .dishwasher), ("Washer", .laundry), ("Dryer", .laundry),
    ]

    static let nameWords: [(String, DeviceKind)] = [
        ("cam", .camera), ("doorbell", .doorbell), ("chime", .chime), ("plug", .plug), ("bulb", .bulb),
        ("tv", .television), ("printer", .printer), ("thermostat", .thermostat), ("dishwasher", .dishwasher),
        ("oven", .oven), ("fridge", .fridge), ("myq", .garage), ("ting", .sensor), ("iphone", .phone),
        ("ipad", .tablet), ("macbook", .laptop), ("watch", .watch),
    ]

    @Test func whatADeviceStatesDecidesItsKind() {
        for (label, evidence, kind) in Self.stated {
            let found = KindRules.kind(from: evidence)
            #expect(found?.kind == kind, "\(label)")
            #expect(found?.isGuess == false, "\(label)")
            #expect(found?.because.isEmpty == false, "\(label)")
        }
    }

    @Test func homeKitCategoriesMapToKinds() {
        for (category, kind) in Self.homeKit {
            let found = KindRules.kind(from: [b("type", "_hap._tcp"), b("text.ci", category)])
            #expect(found?.kind == kind, "category \(category)")
            #expect(found?.because.contains(b("text.ci", category)) == true, "category \(category)")
        }
    }

    @Test func homeConnectTypesMapToKinds() {
        for (type, kind) in Self.homeConnect {
            #expect(KindRules.kind(from: [b("type", "_homeconnect._tcp"), b("text.type", type)])?.kind == kind, "\(type)")
        }
    }

    @Test func aWholeWordInTheRouterNameIsAGuess() {
        for (word, kind) in Self.nameWords {
            let found = KindRules.kind(from: [r("porch-\(word)-12.lan")])
            #expect(found?.kind == kind, "\(word)")
            #expect(found?.isGuess == true, "\(word)")
            #expect(found?.because == [r("porch-\(word)-12.lan")], "\(word)")
        }
    }

    @Test func aModelNumberStuckToTheWordStillCounts() {
        let host = b("host", "Sams-iPhone13-Pro-Max.local")
        let found = KindRules.kind(from: [b("type", "_asquic._udp"), host])
        #expect(found?.kind == .phone)
        #expect(found?.isGuess == true)
        #expect(found?.because == [host])
        #expect(KindRules.kind(from: [r("Kitchen-iPad7.lan")])?.kind == .tablet)
        #expect(KindRules.kind(from: [r("den-MacBook2.lan")])?.kind == .laptop)
    }

    @Test func aWordInsideAnotherWordDoesNotCount() {
        #expect(KindRules.kind(from: [r("campus-pc.lan")]) == nil)
        #expect(KindRules.kind(from: [r("nas.home.tv")]) == nil)  // only the device's own label is read
    }

    @Test func mixedCaseAndUnderscoreNamesAreSplitIntoWords() {
        #expect(KindRules.kind(from: [r("WYZE_CAM_OG.lan")])?.kind == .camera)
        #expect(KindRules.kind(from: [r("WyzeCamV3")])?.kind == .camera)
        #expect(KindRules.kind(from: [r("MyQ-C19.lan")])?.kind == .garage)
        #expect(KindRules.kind(from: [r("Wyze\u{FFFD}Outdoor\u{FFFD}Plug.lan")])?.kind == .plug)
    }

    @Test func thePhoneSyncPortIsAPhoneUnlessTheNameSaysOtherwise() {
        // A name can say what the thing is in so many words.
        #expect(KindRules.kind(from: [r("sweepo-vacuum-a97.lan")])?.kind == .vacuum)
        #expect(KindRules.kind(from: [r("roborock-s8.lan")])?.kind == .vacuum)
        #expect(KindRules.kind(from: [r("Roomba-3F01.lan")])?.kind == .vacuum)
        // A group of Cast speakers announces itself like a device; it plays sound, it is not a television.
        let group = KindRules.kind(from: [b("type", "_googlecast._tcp"), b("text.md", "Google Cast Group"), b("text.fn", "Downstairs")])
        #expect(group?.kind == .speaker)
        // The device that leads a group announces both; its own model decides.
        let leader = KindRules.kind(from: [
            b("type", "_googlecast._tcp"), b("text.md", "Google Cast Group"), b("text.md", "Google Nest Hub"),
        ])
        #expect(leader?.kind == .display)
        // Product lines that only ever name one kind of thing, as a router's list shows them.
        let lines: [(String, DeviceKind)] = [
            ("dens-mbp.lan", .laptop), ("Mac-mini.lan", .desktop), ("thinkpad-x1-carbon.lan", .laptop), ("chromebook-a41.lan", .laptop),
            ("bravia-xr-65.lan", .television), ("roku-ultra.lan", .setTopBox), ("firetv-stick-4k.lan", .setTopBox),
            ("fire-tv-cube.lan", .setTopBox), ("Chromecast-Ultra.lan", .setTopBox), ("PS5-4F2A.lan", .console),
            ("xbox-series-x.lan", .console), ("nintendo-switch.lan", .console), ("galaxy-s23-ultra.lan", .phone),
            ("galaxy-tab-s9.lan", .tablet), ("pixel-8-pro.lan", .phone), ("ecovacs-deebot-t20.lan", .vacuum),
            ("eufy-robovac-11s.lan", .vacuum), ("ecobee4.lan", .thermostat), ("brother-hl-l2350dw.lan", .printer),
            ("epson-et-2850.lan", .printer), ("HP-OfficeJet-9010.lan", .printer), ("bose-soundbar-700.lan", .speaker),
            ("kindle-paperwhite.lan", .tablet), ("arlo-pro-4.lan", .camera),
        ]
        for (name, kind) in lines {
            let verdict = KindRules.kind(from: [r(name)])
            #expect(verdict?.kind == kind && verdict?.isGuess == true, "\(name)")
        }
        // Pet gear says what it is in its name.
        #expect(KindRules.kind(from: [r("litter-robot4.lan")])?.kind == .litterBox)
        #expect(KindRules.kind(from: [r("CatGenie-A1.lan")])?.kind == .litterBox)
        #expect(KindRules.kind(from: [r("kitchen-feeder.lan")])?.kind == .petFeeder)
        #expect(KindRules.kind(from: [r("cat-fountain.lan")])?.kind == .petFeeder)
        // Kasa gear goes by its model number, and the number says what it is.
        let kasa: [(String, DeviceKind)] = [
            ("KS225.lan", .lightSwitch), ("HS220.lan", .lightSwitch), ("HS103.lan", .plug), ("KP125M.lan", .plug), ("EP25.lan", .plug),
            ("KL130.lan", .bulb),
        ]
        for (name, kind) in kasa {
            let verdict = KindRules.kind(from: [r(name)])
            #expect(verdict?.kind == kind && verdict?.isGuess == true, "\(name)")
        }
        #expect(KindRules.kind(from: [r("ks225-notes.lan")]) == nil)
        #expect(KindRules.kind(from: [r("hs1.lan")]) == nil)
        // Something that only offers a video stream is most likely a camera; anything else it says wins.
        let streamer = KindRules.kind(from: [p("554"), p("80"), r("closet.lan")])
        #expect(streamer?.kind == .camera && streamer?.isGuess == true)
        #expect(KindRules.kind(from: [p("554"), b("type", "_airplay._tcp"), b("text.model", "AppleTV14,1")])?.kind == .setTopBox)
        let phone = KindRules.kind(from: [p("62078")])
        #expect(phone?.kind == .phone)
        #expect(phone?.isGuess == true)
        #expect(KindRules.kind(from: [p("62078"), r("iPad.lan")])?.kind == .tablet)
    }

    @Test func aGamesConsoleThatPlaysVideoIsNotATelevision() {
        // An Xbox describes itself as a media player and answers to DIAL, as a television does.
        let xbox = [
            b("type", "_xboxda._tcp"), b("host", "XBOX.local"), b("text.fn", "XBOX"), b("text.md", "XboxSeriesX"),
            u("deviceType", "urn:schemas-upnp-org:device:MediaRenderer:1"), u("deviceType", "urn:dial-multiscreen-org:device:dial:1"),
            u("manufacturer", "Microsoft Corporation"), u("modelName", "Xbox One"), u("friendlyName", "XBOX"),
        ]
        let verdict = KindRules.kind(from: xbox)
        #expect(verdict?.kind == .console && verdict?.isGuess == false)
        // With only a name to go by beside the media player, it is still a console, as a guess.
        let named = KindRules.kind(from: [r("PS5-4F2A.lan"), u("deviceType", "urn:dial-multiscreen-org:device:dial:1")])
        #expect(named?.kind == .console && named?.isGuess == true)
        // A television that mirrors a screen stays one, whatever it is called.
        let television = KindRules.kind(from: [r("xbox-room-tv.lan"), u("deviceType", "urn:samsung.com:device:ScreenMirroring:1")])
        #expect(television?.kind == .television)
    }

    @Test func speakerServicesOnATelevisionDoNotMakeItASpeaker() {
        let evidence = [b("type", "_spotify-connect._tcp"), b("type", "_googlecast._tcp"), u("deviceType", "urn:dial-multiscreen-org:device:dial:1")]
        #expect(KindRules.kind(from: evidence)?.kind == .television)
    }

    @Test func aNewMacModelNumberNeedsTheNameToSayLaptop() {
        let named = KindRules.kind(from: [b("text.model", "Mac15,10"), b("name", "Sam’s MacBook Pro")])
        #expect(named?.kind == .laptop)
        #expect(named?.isGuess == false)
        #expect(KindRules.kind(from: [b("text.model", "Mac15,10")])?.isGuess == true)
        #expect(KindRules.kind(from: [b("text.model", "Mac16,10"), b("name", "Office Mac mini")])?.kind == .desktop)
    }

    @Test func noEvidenceOrUnhelpfulEvidenceGivesNothing() {
        #expect(KindRules.kind(from: []) == nil)
        #expect(KindRules.kind(from: [p("80"), r("wlan.lan"), b("type", "_http._tcp")]) == nil)
    }

    @Test func everyCapturedDeviceGetsItsKind() throws {
        let evidence = try FixtureEvidence.byAddress()
        let expected = try Fixture.table("expected-kinds.tsv")
        #expect(expected.count >= 20)
        for row in expected {
            let found = KindRules.kind(from: evidence[row.address] ?? [])
            #expect(found.map { "\($0.kind)" } == row.value, "\(row.address) should be \(row.value); evidence \(evidence[row.address] ?? [])")
            #expect(found?.because.isEmpty == false, "\(row.address)")
        }
    }
}

@Suite struct OwnersBrandTests {
    @Test func aTypedBrandTakesTheSpellingTheAppAlreadyUses() {
        let registry = MakerRegistry(makers: "d0:3f:27\tWyze Labs Inc\n", names: "wyze labs\tWyze\nBSH Hausger\tBosch\n")
        func brand(_ text: String) -> String? { MakerResolver.brand(typed: text, registry: registry) }
        #expect(brand("reolink") == "Reolink")
        #expect(brand("  WYZE ") == "Wyze")
        #expect(brand("bosch") == "Bosch")
        #expect(brand("Sony Corporation") == "Sony")
        // A brand the app has never heard of is kept as it was typed.
        #expect(brand("Bang & Olufsen") == "Bang & Olufsen")
        #expect(brand("   ") == nil)
    }
}

@Suite struct RadioMakerTests {
    @Test func aRadioMakersAddressLeavesTheBrandToTheName() throws {
        let registry = MakerRegistry(makers: "10:20:30\tEspressif Inc.\n", names: "Espressif\tEspressif\n")
        let address = try #require(HardwareAddress("10:20:30:00:00:01"))
        #expect(MakerResolver.maker(hardwareAddress: address, evidence: [r("Litter-Robot4.lan")], registry: registry) == "Litter-Robot")
        #expect(MakerResolver.maker(hardwareAddress: address, evidence: [], registry: registry) == nil)
        #expect(MakerResolver.partMaker(hardwareAddress: address, evidence: [], registry: registry) == "Espressif")
        // The name a chip gives itself until its product renames it is not a brand either.
        #expect(MakerResolver.maker(hardwareAddress: nil, evidence: [r("espressif.lan")], registry: registry) == nil)
        #expect(MakerResolver.partMaker(hardwareAddress: nil, evidence: [r("espressif.lan")], registry: registry) == "Espressif")
        #expect(MakerResolver.partMaker(hardwareAddress: nil, evidence: [r("porch-cam.lan")], registry: registry) == nil)
    }

    @Test func aMakerOfOneKindOfThingSaysWhatItIs() {
        #expect(MakerResolver.onlyKind(madeBy: "Nintendo") == .console)
        #expect(MakerResolver.onlyKind(madeBy: "Roborock") == .vacuum)
        #expect(MakerResolver.onlyKind(madeBy: "Reolink") == .camera)
        #expect(MakerResolver.onlyKind(madeBy: "Samsung") == nil)
        #expect(MakerResolver.onlyKind(madeBy: nil) == nil)
    }

    @Test func aSilentDeviceFromAMakerOfOneKindOfThingIsProbablyThatKind() throws {
        let registry = MakerRegistry(makers: "00:09:bf\tNintendo Co., Ltd.\n10:20:30\tEspressif Inc.\n", names: "Espressif\tEspressif\n")
        var merger = DeviceMerger(registry: registry)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        merger.merge(.neighbour(NeighbourEntry(address: try #require(IPv4("192.168.1.40")), hardwareAddress: HardwareAddress("00:09:bf:00:00:01"))), at: now)
        merger.merge(.neighbour(NeighbourEntry(address: try #require(IPv4("192.168.1.41")), hardwareAddress: HardwareAddress("10:20:30:00:00:01"))), at: now)
        let console = try #require(merger.devices.first { $0.maker == "Nintendo" })
        #expect(console.kind == .console && console.kindIsGuess)
        let quiet = try #require(merger.devices.first { $0.partMaker == "Espressif" })
        #expect(quiet.maker == nil && quiet.kind == .unknown)
    }
}

@Suite struct MakerResolverTests {
    @Test func aNameCanCarryItsMaker() {
        func maker(_ name: String) -> String? { MakerResolver.maker(hardwareAddress: nil, evidence: [r(name)], registry: .bundled) }
        #expect(maker("litter-robot4.lan") == "Litter-Robot")
        #expect(maker("roborock-vacuum-a97.lan") == "Roborock")
        // Espressif makes the Wi-Fi chip inside other brands' gadgets; it is never the name on the box.
        #expect(maker("espressif.lan") == nil)
        #expect(maker("KS225.lan") == "Kasa")
        #expect(maker("HS103.lan") == "Kasa")
        #expect(maker("TL-SG116E.lan") == "TP-Link")
        #expect(maker("Presence-Sensor-FP2-0A1B.lan") == "Aqara")
        let brands = [
            ("dens-mbp.lan", "Apple"), ("PS5-4F2A.lan", "Sony"), ("xbox-series-x.lan", "Microsoft"), ("nintendo-switch.lan", "Nintendo"),
            ("thinkpad-x1-carbon.lan", "Lenovo"), ("galaxy-s23-ultra.lan", "Samsung"), ("pixel-8-pro.lan", "Google"),
            ("ecovacs-deebot-t20.lan", "Ecovacs"), ("eufy-robovac-11s.lan", "eufy"), ("brother-hl-l2350dw.lan", "Brother"),
            ("epson-et-2850.lan", "Epson"), ("canon-ts3500.lan", "Canon"), ("firetv-stick-4k.lan", "Amazon"), ("arlo-pro-4.lan", "Arlo"),
            ("dyson-tp07.lan", "Dyson"), ("dell-xps-13.lan", "Dell"), ("bose-soundbar-700.lan", "Bose"), ("tapo-c210.lan", "Tapo"),
            ("lg-oled-c3.lan", "LG"), ("ring-doorbell-pro.lan", "Ring"),
        ]
        for (name, brand) in brands { #expect(maker(name) == brand, "\(name)") }
        #expect(maker("presence-sensor.lan") == nil)
        // Two letters alone are not a maker.
        #expect(maker("tl.lan") == nil)
        #expect(maker("robot.lan") == nil)
    }

    @Test func googlesNestGearFilesUnderNest() {
        func maker(_ evidence: [Evidence]) -> String? { MakerResolver.maker(hardwareAddress: nil, evidence: evidence, registry: .bundled) }
        // One mesh point states its maker as Google, another only has Nest in its name. Both are Nest to whoever bought them.
        #expect(maker([u("manufacturer", "Google Inc."), u("modelName", "OnHub"), u("friendlyName", "Nest Wifi Mesh #0A1B")]) == "Nest")
        #expect(maker([r("Nest-Wifi-Mesh-0A1B.lan")]) == "Nest")
        #expect(maker([b("type", "_googlecast._tcp"), b("text.md", "Google Nest Hub Max"), b("text.fn", "Den Display")]) == "Nest")
        #expect(maker([u("manufacturer", "Google Inc."), u("modelName", "Nest Wifi point")]) == "Nest")
        // Google gear that is not Nest stays Google.
        #expect(maker([u("manufacturer", "Google Inc."), u("modelName", "Chromecast")]) == "Google")
        #expect(maker([b("type", "_googlecast._tcp"), b("text.md", "Chromecast Ultra")]) == "Google")
        // A Nest name on someone else's product does not change who made it.
        #expect(maker([u("manufacturer", "Sony Corporation"), u("friendlyName", "Nest room TV")]) == "Sony")
    }

    static let registry = MakerRegistry(makers: "d0:3f:27\tOtherco Devices, Inc.\n", names: "sony\tSony\n")

    @Test func aStatedMakerBeatsTheRegistry() throws {
        let address = try #require(HardwareAddress("d0:3f:27:01:02:03"))
        let stated = MakerResolver.maker(hardwareAddress: address, evidence: [u("manufacturer", "Sony Corporation")], registry: Self.registry)
        #expect(stated == "Sony")
        #expect(MakerResolver.maker(hardwareAddress: address, evidence: [], registry: Self.registry) == "Otherco Devices")
    }

    @Test func aBrandWordWithAModelNumberStuckToItStillCounts() {
        let evidence = [b("host", "Sams-iPhone13-Pro-Max.local")]
        #expect(MakerResolver.maker(hardwareAddress: nil, evidence: evidence, registry: .bundled) == "Apple")
    }

    @Test func aBrandWordInTheNameIsTheLastResort() {
        #expect(MakerResolver.maker(hardwareAddress: nil, evidence: [r("WYZE_CAM_OG.lan")], registry: Self.registry) == "Wyze")
        #expect(MakerResolver.maker(hardwareAddress: nil, evidence: [b("text.model", "AppleTV14,1")], registry: Self.registry) == "Apple")
        #expect(MakerResolver.maker(hardwareAddress: nil, evidence: [r("wlan.lan"), p("80")], registry: Self.registry) == nil)
    }

    @Test func capturedDevicesGetTheirMakers() throws {
        let evidence = try FixtureEvidence.byAddress()
        let expected = ["192.168.1.24": "Wyze", "192.168.1.45": "Bosch", "192.168.1.100": "Linksys", "192.168.1.216": "Sony",
                        "192.168.1.217": "Apple", "192.168.1.200": "Apple", "192.168.1.231": "myQ", "192.168.1.1": "Linksys"]
        for (address, maker) in expected {
            let found = MakerResolver.maker(hardwareAddress: nil, evidence: evidence[address] ?? [], registry: .bundled)
            #expect(found == maker, "\(address)")
        }
    }
}

/// A home automation server as one announces itself: its own service, and the things it passes on to
/// HomeKit and to music apps, which say what *they* are, not what the server is.
private let homeServer: [Evidence] = [
    b("type", "_hap._tcp"), b("name", "Den OLED TV 9F00AA"), b("text.ci", "31"), b("text.md", "Samsung OLED TV"),
    b("type", "_spotify-connect._tcp"), b("name", "Home Assistant"), b("host", "93e4026f-spotify.local"),
    b("type", "_home-assistant._tcp"), b("name", "Home"), b("text.version", "2026.12.3"),
    b("host", "49c1c3f1d985f1da2d052dd03462a7f8.local"), r("homeassistant.lan"),
]

@Suite struct HomeServerTests {
    @Test func aHomeAssistantServerIsAHubWhateverItPassesOn() throws {
        let verdict = try #require(KindRules.kind(from: homeServer))
        #expect(verdict.kind == .hub && !verdict.isGuess)
        #expect(verdict.because.first?.value == "_home-assistant._tcp")
        // Whichever announcement arrives first.
        #expect(KindRules.kind(from: homeServer.reversed())?.kind == .hub)
    }

    @Test func itIsCalledHomeAssistantAndTheTelevisionItPassesOnIsNotItsMakerOrModel() {
        #expect(MakerResolver.maker(hardwareAddress: nil, evidence: homeServer, registry: .bundled) == "Home Assistant")
        #expect(Naming.deviceName(from: homeServer) == "Home Assistant")
        #expect(Naming.deviceName(from: homeServer.reversed()) == "Home Assistant")
        #expect(Naming.model(from: homeServer) == nil)
    }

    @Test func aTelevisionThatSpeaksHomeKitItselfIsStillATelevision() {
        let television = [b("type", "_hap._tcp"), b("name", "Den TV"), b("text.ci", "31"), b("text.md", "Samsung OLED TV")]
        #expect(KindRules.kind(from: television)?.kind == .television)
        #expect(Naming.model(from: television) == "Samsung OLED TV")
        #expect(MakerResolver.maker(hardwareAddress: nil, evidence: television, registry: .bundled) == "Samsung")
    }
}

/// Devices as a second home network announced them, each one the rules first got wrong.
@Suite struct SecondHomeTests {
    @Test func aHomePodIsASpeakerEvenThoughItAlsoReportsTheRoomTemperature() {
        let homePod = [
            b("type", "_hap._tcp"), b("text.ci", "10"), b("text.md", "HomePod"), b("type", "_airplay._tcp"),
            b("text.model", "AudioAccessory6,1"),
        ]
        let verdict = KindRules.kind(from: homePod)
        #expect(verdict?.kind == .speaker && verdict?.isGuess == false)
        #expect(Naming.model(from: homePod) == "HomePod")
    }

    @Test func aTelevisionThatAlsoPlaysSpotifyIsATelevision() {
        let television = [
            b("type", "_spotify-connect._tcp"), b("type", "_airplay._tcp"),
            u("deviceType", "urn:dial-multiscreen-org:device:dialreceiver:1"), u("deviceType", "urn:samsung.com:device:ScreenMirroring:1"),
            u("deviceType", "urn:schemas-upnp-org:device:MediaRenderer:1"), u("manufacturer", "Samsung"), u("modelName", "QN65S90CAFXZA"),
        ]
        let verdict = KindRules.kind(from: television)
        #expect(verdict?.kind == .television && verdict?.isGuess == false)
        // Streaming sticks answer to DIAL too, so that alone is a guess.
        let dial = KindRules.kind(from: [u("deviceType", "urn:dial-multiscreen-org:device:dial:1")])
        #expect(dial?.kind == .television && dial?.isGuess == true)
        // A speaker that plays Spotify, and describes itself as one, stays a speaker.
        let speaker = [b("type", "_spotify-connect._tcp"), u("deviceType", "urn:schemas-upnp-org:device:ZonePlayer:1")]
        #expect(KindRules.kind(from: speaker)?.kind == .speaker)
    }

    @Test func aHueBridgeIsAHubByPhilipsHue() {
        let bridge = [b("type", "_hue._tcp"), b("text.modelid", "BSB002"), u("manufacturer", "Signify"), u("modelName", "Philips hue bridge 2015")]
        let verdict = KindRules.kind(from: bridge)
        #expect(verdict?.kind == .hub && verdict?.isGuess == false)
        #expect(MakerResolver.maker(hardwareAddress: nil, evidence: bridge, registry: .bundled) == "Philips Hue")
    }

    @Test func aBoxThatOffersABackupDiskIsStorageAndAMacThatDoesIsStillAMac() {
        let box = [b("type", "_adisk._tcp"), b("type", "_smb._tcp"), b("text.model", "Xserve"), u("manufacturer", "Synology"), u("modelName", "DS223j")]
        let verdict = KindRules.kind(from: box)
        #expect(verdict?.kind == .storage && verdict?.isGuess == false)
        #expect(KindRules.kind(from: [u("manufacturer", "QNAP Systems, Inc.")])?.kind == .storage)
        let mac = [b("type", "_adisk._tcp"), b("type", "_smb._tcp"), b("text.model", "Mac16,10"), b("name", "Den iMac")]
        #expect(KindRules.kind(from: mac)?.kind == .desktop)
    }

    @Test func aWifiMeshPointIsPartOfTheRouter() {
        let point = [b("type", "_meshcop._udp"), b("name", "Nest Wifi Mesh #8941"), b("text.mn", "Nest Wifi Mesh"), b("text.vn", "Google Inc.")]
        let verdict = KindRules.kind(from: point)
        #expect(verdict?.kind == .router && verdict?.isGuess == false)
        #expect(Naming.model(from: point) == "Nest Wifi Mesh")
        #expect(KindRules.kind(from: [b("name", "Hall Wi-Fi point")])?.kind == .router)
        #expect(KindRules.kind(from: [u("modelName", "Deco X55 Mesh Router")])?.kind == .router)
    }

    @Test func aScreenOnASpeakerIsASmartDisplay() {
        let hub = [b("type", "_googlecast._tcp"), b("text.md", "Google Nest Hub Max"), b("text.fn", "Den Display")]
        let verdict = KindRules.kind(from: hub)
        #expect(verdict?.kind == .display && verdict?.isGuess == false)
        #expect(DeviceKind.display.noun == "smart display")
        #expect(DeviceKind.choices.contains(.display))
        #expect(KindRules.kind(from: [b("name", "Kitchen Echo Show")])?.kind == .display)
        // The speakers in the same family have no screen.
        #expect(KindRules.kind(from: [b("type", "_googlecast._tcp"), b("text.md", "Google Nest Mini")])?.kind == .speaker)
        #expect(KindRules.kind(from: [b("name", "Kitchen Echo Dot")])?.kind == .speaker)
    }

    @Test func threadMeshAloneDoesNotMakeARouter() {
        // Smart displays and speakers carry the smart home's own mesh; that is not Wi-Fi.
        let display = [b("type", "_meshcop._udp"), b("name", "Den display #1A2B"), b("text.mn", "Den Display Max")]
        #expect(KindRules.kind(from: display)?.kind == nil)
    }
}

@Suite struct NamingTests {
    @Test func aRandomIdentifierIsNeverUsedAsAName() {
        // A phone that hides behind a random host name, and the router knows what it is.
        #expect(Naming.deviceName(from: [b("host", "2af4ba15-7018-4335-b247-8d945ccb27ce.local"), r("iPhone.lan")]) == "iPhone")
        #expect(Naming.deviceName(from: [b("host", "2af4ba15-7018-4335-b247-8d945ccb27ce.local")]) == nil)
        #expect(Naming.deviceName(from: [b("name", "QGvPQTxCQcAuXyLXeGPqdTZ8I2lBwwSyW7-6iHpqTCz"), b("host", "93e4026f-spotify.local")]) == nil)
        #expect(Naming.deviceName(from: [r("DCA632f5b4f50000.lan")]) == nil)
        #expect(Naming.deviceName(from: [u("friendlyName", "01d6fb5e-eea4-a8c2-9872-f5f554dad5f9")]) == nil)
        #expect(Naming.deviceName(from: [b("text.fn", "8d945ccb27ce"), b("name", "Den TV")]) == "Den TV")
    }

    @Test func anOwnersNameAndAGeneralWordDoNotOutvoteWhatTheThingIs() {
        // "Cam’s iPhone" is Cam's phone, not a camera, and the last word of "Ring Doorbell Cam" is the least telling.
        let names: [(String, DeviceKind?)] = [
            ("Cam\u{2019}s iPhone", .phone), ("Cam's MacBook Air", .laptop), ("Brother\u{2019}s PC", nil),
            ("Mac\u{2019}s iPad mini", .tablet), ("Ring Doorbell Cam", .doorbell), ("TV Soundbar", .speaker),
            ("Galaxy Book4", .laptop), ("Galaxy Projector", nil), ("Galaxy S23 Ultra", .phone), ("Galaxy Z Fold5", .phone),
            ("Galaxy-A54", .phone), ("Galaxy Watch6", .watch),
            // Still what they were.
            ("Porch Cam", .camera), ("Den TV", .television), ("Den\u{2019}s Mac mini", .desktop),
        ]
        for (name, kind) in names {
            #expect(KindRules.kind(from: [b("name", name)])?.kind == kind, "\(name)")
        }
        // Whose it is does not name its maker either.
        #expect(MakerResolver.maker(hardwareAddress: nil, evidence: [b("name", "Brother\u{2019}s PC")], registry: .bundled) == nil)
    }

    @Test func anAppsSessionNameIsNotTheDevicesName() {
        // A phone sharing a listening session announces the session, not itself.
        let session = Evidence(
            source: .bonjour, key: "name", value: "Spotify Group Session [4Kq9z]", origin: "_spotify-social-listening._tcp")
        #expect(Naming.deviceName(from: [session, b("host", "Den-Phone.local")]) == "Den Phone")
        #expect(Naming.deviceName(from: [session]) == nil)
    }

    @Test func aNameWithAShortCodeOrAModelNumberInItIsStillAName() {
        #expect(Naming.deviceName(from: [b("name", "HASS Bridge b6467C")]) == "HASS Bridge b6467C")
        #expect(Naming.deviceName(from: [r("Linksys10001.lan")]) == "Linksys10001")
        #expect(Naming.deviceName(from: [b("name", "K-65XR80")]) == "K-65XR80")
        #expect(Naming.deviceName(from: [r("SamsMacBookProM3Max.lan")]) == "SamsMacBookProM3Max")
        #expect(Naming.deviceName(from: [r("decade2024.lan")]) == "decade2024")
        #expect(Naming.deviceName(from: [b("host", "connector_9fb7.local")]) == "connector 9fb7")
    }

    @Test func aFriendlyNameBeatsAnIdentifier() {
        let evidence = [b("name", "BRAVIA-4K-AE2-76faf86a2f36ccd4616dad1ae383ea35"), b("text.fn", "Family room")]
        #expect(Naming.deviceName(from: evidence) == "Family room")
    }

    @Test func theMostCommonAnnouncedNameWinsAndPrefixesAreDropped() {
        let evidence = [
            b("name", "5ECD391E8051@Family Room"), b("name", "Family Room"), b("name", "70-35-60-63.1 Family Room"),
            b("name", "01d6fb5e-eea4-a8c2-9872-f5f554dad5f9"), b("name", "Family Room"),
        ]
        #expect(Naming.deviceName(from: evidence) == "Family Room")
    }

    @Test func theRouterNameIsTidiedAndUsedLast() {
        #expect(Naming.deviceName(from: [r("Wyze\u{FFFD}Outdoor\u{FFFD}Plug.hsd1.example.net")]) == "Wyze Outdoor Plug")
        #expect(Naming.deviceName(from: [r("Dining-Room.lan"), b("host", "Kitchen-Speaker.local")]) == "Kitchen Speaker")
        #expect(Naming.deviceName(from: [p("80")]) == nil)
    }

    @Test func anXboxGoesByTheModelItAnnouncesAsItself() {
        // It tells media players it is an "Xbox One" whichever Xbox it is.
        #expect(Naming.model(from: [u("modelName", "Xbox One"), b("text.md", "XboxSeriesX")]) == "Xbox Series X")
        #expect(Naming.model(from: [u("modelName", "Xbox One")]) == "Xbox One")
    }

    @Test func theModelComesFromWhatTheDeviceStates() {
        #expect(Naming.model(from: [b("text.model", "J255AP"), b("text.md", "0,1,2"), b("text.am", "AppleTV14,1")]) == "AppleTV14,1")
        #expect(Naming.model(from: [u("modelName", "WHW03"), b("text.md", "Other")]) == "WHW03")
        #expect(Naming.model(from: [b("text.vib", "HBL87M53UC")]) == "HBL87M53UC")
        #expect(Naming.model(from: [p("80")]) == nil)
    }

    @Test func capturedDevicesGetReadableNames() throws {
        let evidence = try FixtureEvidence.byAddress()
        #expect(Naming.deviceName(from: evidence["192.168.1.216"] ?? []) == "Family room")
        #expect(Naming.deviceName(from: evidence["192.168.1.217"] ?? []) == "Family Room")
        #expect(Naming.deviceName(from: evidence["192.168.1.45"] ?? []) == "Oven BOSCH HBL87M53UC")
        #expect(Naming.deviceName(from: evidence["192.168.1.24"] ?? []) == "Wyze Outdoor Plug")
        #expect(Naming.model(from: evidence["192.168.1.217"] ?? []) == "AppleTV14,1")
    }
}

/// From the check run: the router showed as "master" on one launch and by its real name on the next.
@Suite struct SteadyNameTests {
    private let http = Evidence(source: .bonjour, key: "name", value: "Linksys10002", origin: "_http._tcp")
    private let messaging = Evidence(source: .bonjour, key: "name", value: "master", origin: "_omsg._tcp")
    private let described = Evidence(source: .upnp, key: "friendlyName", value: "Linksys10002")

    @Test func aNameTwoSourcesAgreeOnWinsWhicheverAnnouncementCameFirst() {
        #expect(Naming.deviceName(from: [messaging, http, described]) == "Linksys10002")
        #expect(Naming.deviceName(from: [http, messaging, described]) == "Linksys10002")
        #expect(Naming.deviceName(from: [described, messaging, http]) == "Linksys10002")
    }

    @Test func aBonjourNameStillComesBeforeADescriptionsName() {
        let other = Evidence(source: .upnp, key: "friendlyName", value: "WPS Access Point")
        #expect(Naming.deviceName(from: [messaging, other]) == "master")
    }
}
