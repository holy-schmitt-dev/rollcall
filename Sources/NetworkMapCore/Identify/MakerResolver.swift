/// Works out who made a device: what it states, then its hardware address, then a brand word in its name.
public enum MakerResolver {
    public static func maker(hardwareAddress: HardwareAddress?, evidence: [Evidence], registry: MakerRegistry) -> String? {
        let facts = Facts(evidence)
        let maker = plainMaker(hardwareAddress: hardwareAddress, evidence: evidence, facts: facts, registry: registry)
        // Google sells its home gear as Nest, and that is the name on the box: all of it files under Nest.
        if maker == "Google" {
            let model = Naming.model(from: evidence).map(Naming.words) ?? []
            if model.contains("nest") || facts.names.contains(where: { $0.words.contains("nest") }) { return "Nest" }
        }
        return maker
    }

    /// Who made the device's radio, when that is all that points to a maker: a company that makes Wi-Fi
    /// chips for other brands' products. Found by the hardware address, or by the name such a chip gives
    /// itself until the product it is in renames it.
    public static func partMaker(hardwareAddress: HardwareAddress?, evidence: [Evidence], registry: MakerRegistry) -> String? {
        if let hardwareAddress, let part = registry.partMaker(for: hardwareAddress) { return part }
        return Facts(evidence).names.contains { $0.words.contains("espressif") } ? "Espressif" : nil
    }

    /// The brand for what the owner typed. A brand the app already knows takes the spelling the app uses,
    /// so "reolink" joins the devices already under "Reolink"; any other is kept as typed.
    public static func brand(typed text: String, registry: MakerRegistry) -> String? {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return nil }
        let lowered = typed.lowercased()
        if let known = brandWords.first(where: { $0.1.lowercased() == lowered }) { return known.1 }
        if let known = oneKindMakers.keys.first(where: { $0.lowercased() == lowered }) { return known }
        return registry.knownBrand(typed) ?? registry.brand(stated: typed)
    }

    /// Some companies make one kind of thing, so a silent device of theirs is probably that.
    public static func onlyKind(madeBy maker: String?) -> DeviceKind? {
        maker.flatMap { oneKindMakers[$0] }
    }

    private static let oneKindMakers: [String: DeviceKind] = [
        "Nintendo": .console, "Roborock": .vacuum, "iRobot": .vacuum, "Ecovacs": .vacuum, "Reolink": .camera, "Arlo": .camera,
        "Sonos": .speaker, "myQ": .garage, "Litter-Robot": .litterBox, "Synology": .storage, "Ting": .sensor,
    ]

    private static func plainMaker(hardwareAddress: HardwareAddress?, evidence: [Evidence], facts: Facts, registry: MakerRegistry) -> String? {
        if facts.isHomeAssistant { return "Home Assistant" }
        // The bridge states the company behind it; people know it by the name on the box.
        if facts.service("_hue._tcp") != nil { return "Philips Hue" }
        let stated = facts.values(.upnp, "manufacturer") + ["manufacturer", "brand", "usb_MFG", "mfg"].flatMap(facts.text)
        if let name = stated.first(where: { !$0.value.isEmpty }) { return registry.brand(stated: name.value) }
        if let hardwareAddress, let maker = registry.maker(for: hardwareAddress) { return maker }
        if AppleModels.identifier(in: facts) != nil { return "Apple" }
        for name in facts.names {
            if let match = brandWords.first(where: { name.words.contains($0.0) }) { return match.1 }
            if name.words.isSuperset(of: ["litter", "robot"]) { return "Litter-Robot" }
            // Aqara's presence sensor goes by "Presence-Sensor-FP2" and a serial.
            if name.words.isSuperset(of: ["presence", "sensor", "fp2"]) { return "Aqara" }
            if Kasa.kind(ofName: Naming.label(name.evidence.value)) != nil { return "Kasa" }
            // TP-Link network gear is named "TL-" and a model number, such as TL-SG116E.
            if name.words.contains("tl"), name.words.contains(where: isModelNumber) { return "TP-Link" }
        }
        // A model that starts with its maker: "Samsung OLED TV".
        if let model = Naming.model(from: evidence) {
            let words = Naming.words(in: model)
            if let match = brandWords.first(where: { words.contains($0.0) }) { return match.1 }
        }
        return nil
    }

    /// Two letters, three or four digits and perhaps a letter or two: "sg116e", "wr841n".
    private static func isModelNumber(_ word: String) -> Bool {
        let letters = word.prefix(while: \.isLetter)
        let digits = word.dropFirst(letters.count).prefix(while: \.isNumber)
        let tail = word.dropFirst(letters.count + digits.count)
        return letters.count == 2 && (3...4).contains(digits.count) && tail.count <= 2 && tail.allSatisfy(\.isLetter)
    }

    /// Whether a word is one of the brand names the app knows, whatever its case.
    static func isBrandWord(_ word: String) -> Bool {
        let word = word.lowercased()
        return brandWords.contains { $0.0 == word || $0.1.lowercased() == word }
    }

    private static let brandWords: [(String, String)] = [
        ("wyze", "Wyze"), ("bosch", "Bosch"), ("linksys", "Linksys"), ("velop", "Linksys"), ("sony", "Sony"),
        ("bravia", "Sony"), ("apple", "Apple"), ("iphone", "Apple"), ("ipad", "Apple"), ("macbook", "Apple"),
        ("imac", "Apple"), ("homepod", "Apple"), ("appletv", "Apple"), ("myq", "myQ"), ("ecobee", "ecobee"),
        ("ting", "Ting"), ("sonos", "Sonos"), ("roku", "Roku"), ("nest", "Nest"), ("chromecast", "Google"),
        ("google", "Google"), ("samsung", "Samsung"), ("eero", "eero"), ("kindle", "Amazon"), ("echo", "Amazon"), ("hp", "HP"),
        ("roborock", "Roborock"), ("roomba", "iRobot"), ("reolink", "Reolink"), ("petkit", "PETKIT"), ("petlibro", "PETLIBRO"),
        ("catgenie", "CatGenie"), ("mbp", "Apple"), ("ps4", "Sony"), ("ps5", "Sony"), ("playstation", "Sony"),
        ("xbox", "Microsoft"), ("nintendo", "Nintendo"), ("thinkpad", "Lenovo"), ("galaxy", "Samsung"), ("pixel", "Google"),
        ("ecovacs", "Ecovacs"), ("deebot", "Ecovacs"), ("eufy", "eufy"), ("robovac", "eufy"), ("brother", "Brother"),
        ("epson", "Epson"), ("canon", "Canon"), ("firetv", "Amazon"), ("arlo", "Arlo"), ("dyson", "Dyson"), ("dell", "Dell"),
        ("bose", "Bose"), ("tapo", "Tapo"), ("kasa", "Kasa"), ("lg", "LG"), ("ring", "Ring"),
    ]
}
