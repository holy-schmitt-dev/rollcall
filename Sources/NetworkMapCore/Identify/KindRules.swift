/// Decides what kind of thing a device is. Rules run strongest first: what the device states about
/// itself, then the services it offers, then its name, then its open ports.
public enum KindRules {
    public typealias Verdict = (kind: DeviceKind, because: [Evidence], isGuess: Bool)

    public static func kind(from evidence: [Evidence]) -> Verdict? {
        let facts = Facts(evidence)
        let rules: [(Facts) -> Verdict?] = [
            homeAssistant, hueBridge, homeConnect, appleModel, homeKit, gateway, wifiMesh, printer, storage, gamesConsole,
            googleCast, screen,
            speaker, accessPoint, nameWords, phonePort, videoStream,
        ]
        for rule in rules {
            if let verdict = rule(facts) { return verdict }
        }
        return nil
    }

    /// A home automation server says so itself. It also announces the televisions, speakers and lights it
    /// passes on to HomeKit, so it is asked first.
    private static func homeAssistant(_ facts: Facts) -> Verdict? {
        facts.service("_home-assistant._tcp").map { (.hub, [$0], false) }
    }

    private static func hueBridge(_ facts: Facts) -> Verdict? {
        facts.service("_hue._tcp").map { (.hub, [$0], false) }
    }

    /// A model or a name that says Wi-Fi mesh, Wi-Fi point or mesh router is part of the network's router.
    /// The smart home's own mesh (`_meshcop._udp`, on speakers and displays) is not Wi-Fi and does not count.
    private static func wifiMesh(_ facts: Facts) -> Verdict? {
        let models = (facts.text("mn") + facts.text("md") + facts.values(.upnp, "modelName")).map { ($0, Naming.words(in: $0.value)) }
        for (evidence, words) in models + facts.names.map({ ($0.evidence, $0.words) }) {
            let wifi = words.contains("wifi") || words.isSuperset(of: ["wi", "fi"])
            if wifi, !words.isDisjoint(with: ["mesh", "point", "router", "extender"]) { return (.router, [evidence], false) }
            if words.isSuperset(of: ["mesh", "router"]) { return (.router, [evidence], false) }
        }
        return nil
    }

    /// Something that offers a disk for Mac backups, or is made by a company that makes only storage boxes.
    /// A Mac that shares a disk states its own model, and that rule runs first.
    private static func storage(_ facts: Facts) -> Verdict? {
        if let disk = facts.service("_adisk._tcp") { return (.storage, [disk], false) }
        let makers = facts.values(.upnp, "manufacturer")
        return makers.first { maker in ["synology", "qnap"].contains { maker.value.lowercased().contains($0) } }.map { (.storage, [$0], false) }
    }

    /// A games console says which one it is in its model, or failing that its name. Consoles play video
    /// too, so they also describe themselves as media players; that must not make one a television.
    private static func gamesConsole(_ facts: Facts) -> Verdict? {
        let models = facts.text("md") + facts.values(.upnp, "modelName")
        let lines = ["xbox", "playstation", "nintendo"]
        if let model = models.first(where: { model in lines.contains { model.value.lowercased().contains($0) } }) {
            return (.console, [model], false)
        }
        // A television that mirrors a screen is one whatever it is called.
        guard facts.deviceType(containing: "ScreenMirroring") == nil else { return nil }
        let words: Set<String> = ["xbox", "playstation", "ps4", "ps5", "nintendo"]
        return facts.names.first { !$0.words.isDisjoint(with: words) }.map { (.console, [$0.evidence], true) }
    }

    /// A television says it can mirror a screen. One that only answers to DIAL may be a streaming stick.
    private static func screen(_ facts: Facts) -> Verdict? {
        if let mirror = facts.deviceType(containing: "ScreenMirroring") { return (.television, [mirror], false) }
        return (facts.deviceType(containing: "dialreceiver") ?? facts.deviceType(containing: ":dial:")).map { (.television, [$0], true) }
    }

    private static func homeConnect(_ facts: Facts) -> Verdict? {
        guard let service = facts.service("_homeconnect._tcp") else { return nil }
        let kinds: [String: DeviceKind] = [
            "oven": .oven, "fridgefreezer": .fridge, "refrigerator": .fridge, "freezer": .fridge,
            "dishwasher": .dishwasher, "washer": .laundry, "dryer": .laundry, "washerdryer": .laundry,
        ]
        for stated in facts.text("type") {
            if let kind = kinds[stated.value.lowercased()] { return (kind, [service, stated], false) }
        }
        return nil
    }

    private static func homeKit(_ facts: Facts) -> Verdict? {
        guard let service = facts.service("_hap._tcp", "_hap._udp") else { return nil }
        let categories: [String: DeviceKind] = [
            "2": .hub, "4": .garage, "5": .bulb, "7": .plug, "8": .lightSwitch, "9": .thermostat, "10": .sensor,
            "16": .router, "17": .camera, "18": .doorbell, "24": .setTopBox, "26": .speaker, "31": .television, "33": .router,
        ]
        for category in facts.text("ci") {
            if let kind = categories[category.value] { return (kind, [service, category], false) }
        }
        return nil
    }

    private static func gateway(_ facts: Facts) -> Verdict? {
        facts.deviceType(containing: "InternetGatewayDevice").map { (.router, [$0], false) }
    }

    private static func printer(_ facts: Facts) -> Verdict? {
        facts.service("_ipp._tcp", "_ipps._tcp", "_printer._tcp", "_pdl-datastream._tcp").map { (.printer, [$0], false) }
    }

    private static func appleModel(_ facts: Facts) -> Verdict? {
        guard let model = AppleModels.identifier(in: facts) else { return nil }
        if let kind = AppleModels.kind(of: model.value) { return (kind, [model], false) }
        for name in facts.names {
            if name.words.contains("macbook") { return (.laptop, [model, name.evidence], false) }
            if !name.words.isDisjoint(with: ["imac", "mini", "studio"]) { return (.desktop, [model, name.evidence], false) }
        }
        return (.laptop, [model], true)
    }

    private static func googleCast(_ facts: Facts) -> Verdict? {
        guard let service = facts.service("_googlecast._tcp") else { return nil }
        // A group of Cast speakers is announced by the device that leads it, beside that device's own model.
        let models = facts.text("md")
        let isGroup: (Evidence) -> Bool = { $0.value.lowercased().contains("cast group") }
        if models.allSatisfy(isGroup), let group = models.first { return (.speaker, [service, group], false) }
        if let model = models.first(where: { !isGroup($0) }) {
            let name = model.value.lowercased()
            if name.contains("chromecast") { return (.setTopBox, [service, model], false) }
            if name.contains("nest hub") || name.contains("smart display") { return (.display, [service, model], false) }
            if ["google home", "home mini", "nest mini", "nest audio"].contains(where: name.contains) {
                return (.speaker, [service, model], false)
            }
        }
        if let screen = facts.deviceType(containing: "MediaRenderer") ?? facts.deviceType(containing: ":dial:") {
            return (.television, [service, screen], false)
        }
        return (.television, [service], true)
    }

    private static func speaker(_ facts: Facts) -> Verdict? {
        facts.service("_sonos._tcp", "_spotify-connect._tcp").map { (.speaker, [$0], false) }
    }

    /// A Wi-Fi Alliance device is something that runs a Wi-Fi network: a router or one of its mesh nodes.
    private static func accessPoint(_ facts: Facts) -> Verdict? {
        facts.deviceType(containing: "WFADevice").map { (.router, [$0], true) }
    }

    private static let wordKinds: [(String, DeviceKind)] = [
        ("appletv", .setTopBox), ("doorbell", .doorbell), ("dbd", .doorbell),
        ("chime", .chime), ("plug", .plug), ("bulb", .bulb), ("printer", .printer),
        ("thermostat", .thermostat), ("dishwasher", .dishwasher), ("oven", .oven), ("fridge", .fridge),
        ("myq", .garage), ("ting", .sensor), ("iphone", .phone), ("ipad", .tablet), ("macbook", .laptop),
        ("imac", .desktop), ("homepod", .speaker), ("watch", .watch), ("router", .router), ("linksys", .router),
        ("velop", .router), ("eero", .router), ("orbi", .router), ("echo", .speaker),
        ("vacuum", .vacuum), ("roborock", .vacuum), ("roomba", .vacuum),
        ("litter", .litterBox), ("litterbox", .litterBox), ("litterrobot", .litterBox), ("catgenie", .litterBox),
        ("feeder", .petFeeder), ("fountain", .petFeeder), ("petlibro", .petFeeder), ("surefeed", .petFeeder),
        // Product lines that only ever name one kind of thing.
        ("mbp", .laptop), ("thinkpad", .laptop), ("chromebook", .laptop), ("bravia", .television), ("roku", .setTopBox),
        ("firetv", .setTopBox), ("chromecast", .setTopBox), ("ps4", .console), ("ps5", .console), ("playstation", .console),
        ("xbox", .console), ("nintendo", .console), ("pixel", .phone), ("deebot", .vacuum),
        ("robovac", .vacuum), ("ecobee", .thermostat), ("brother", .printer), ("epson", .printer), ("officejet", .printer),
        ("laserjet", .printer), ("deskjet", .printer), ("soundbar", .speaker), ("kindle", .tablet), ("arlo", .camera),
        // General words go last: in "Ring Doorbell Cam" and "TV Soundbar" the other word is the telling one.
        ("cam", .camera), ("camera", .camera), ("tv", .television),
    ]

    /// Samsung's Galaxy name covers phones, tablets, laptops, watches and more; the word after it says which.
    private static func galaxy(_ words: Set<String>) -> DeviceKind? {
        if words.contains("book") { return .laptop }
        if words.contains("tab") { return .tablet }
        if !words.isDisjoint(with: ["fold", "flip", "note"]) { return .phone }
        // The phone series: S23, A54, M33, Z…
        let isPhone = words.contains { word in
            guard (2...5).contains(word.count), let first = word.first, "sazm".contains(first) else { return false }
            return word.dropFirst().first?.isNumber == true
        }
        return isPhone ? .phone : nil
    }

    private static func nameWords(_ facts: Facts) -> Verdict? {
        for name in facts.names {
            if name.words.isSuperset(of: ["apple", "tv"]) { return (.setTopBox, [name.evidence], true) }
            if name.words.isSuperset(of: ["echo", "show"]) { return (.display, [name.evidence], true) }
            if name.words.isSuperset(of: ["fire", "tv"]) { return (.setTopBox, [name.evidence], true) }
            if name.words.isSuperset(of: ["galaxy", "tab"]) { return (.tablet, [name.evidence], true) }
            if name.words.isSuperset(of: ["mac", "mini"]) { return (.desktop, [name.evidence], true) }
            if name.words.contains("galaxy"), let kind = galaxy(name.words) { return (kind, [name.evidence], true) }
            if let match = wordKinds.first(where: { name.words.contains($0.0) }) { return (match.1, [name.evidence], true) }
            if let kasa = Kasa.kind(ofName: Naming.label(name.evidence.value)) { return (kasa, [name.evidence], true) }
        }
        return nil
    }

    /// Something that offers a video stream (port 554) and says nothing else about itself is most likely a camera.
    private static func videoStream(_ facts: Facts) -> Verdict? {
        facts.values(.port, "open").first { $0.value == "554" }.map { (.camera, [$0], true) }
    }

    /// Port 62078 is how iPhones and iPads sync. The hardware address would say more, but macOS hides it.
    private static func phonePort(_ facts: Facts) -> Verdict? {
        facts.values(.port, "open").first { $0.value == "62078" }.map { (.phone, [$0], true) }
    }
}
