/// Picks a readable name and model for a device out of what it announced.
public enum Naming {
    public static func deviceName(from evidence: [Evidence]) -> String? {
        let facts = Facts(evidence)
        if facts.isHomeAssistant { return "Home Assistant" }
        if let friendly = facts.text("fn").first(where: { !looksLikeIdentifier($0.value) }) { return friendly.value }

        var counts: [String: Int] = [:]
        var order: [String] = []
        for announced in facts.values(.bonjour, "name") {
            // An app sharing a session announces the session, not the device it runs on.
            if let origin = announced.origin, sessionServices.contains(origin) { continue }
            let name = announced.value.split(separator: "@").last.map(String.init) ?? announced.value
            guard !name.isEmpty, !looksLikeIdentifier(name) else { continue }
            if counts[name] == nil { order.append(name) }
            counts[name, default: 0] += 1
        }
        // A name the device's description also gives is the one it goes by, whichever announcement came first.
        for described in facts.values(.upnp, "friendlyName") where counts[described.value] != nil {
            counts[described.value, default: 0] += 1
        }
        if let best = order.max(by: { (counts[$0] ?? 0) < (counts[$1] ?? 0) }) { return best }

        if let friendly = facts.values(.upnp, "friendlyName").first(where: { !looksLikeIdentifier($0.value) }) { return friendly.value }
        // A phone that hides behind a random host name is not called by it; the next name down is used, or none.
        if let host = facts.values(.bonjour, "host").map({ label($0.value) }).first(where: { !looksLikeIdentifier($0) }) {
            return readable(host)
        }
        if let name = facts.values(.routerName, "name").map({ label($0.value) }).first(where: { !looksLikeIdentifier($0) }) {
            return readable(name)
        }
        return nil
    }

    /// Services whose announced name is a session an app is sharing, not the name of the device.
    static let sessionServices: Set<String> = ["_spotify-social-listening._tcp"]

    public static func model(from evidence: [Evidence]) -> String? {
        let facts = Facts(evidence)
        // What a home automation server passes on to HomeKit states its own model, not the server's.
        if facts.isHomeAssistant { return nil }
        // An Xbox tells media players it is an "Xbox One" whichever Xbox it is; what it announces as itself
        // ("XboxSeriesX") is the one to show.
        if let xbox = facts.text("md").first(where: { $0.value.lowercased().hasPrefix("xbox") }) { return spaced(xbox.value) }
        if let model = facts.values(.upnp, "modelName").first { return model.value }
        for key in ["vib", "md", "am", "rpMd", "model", "ty", "mn"] {
            for stated in facts.text(key) where !stated.value.isEmpty {
                // AirPlay audio uses "md" for a list of numbers, and "model" can be an internal board name.
                if stated.value.allSatisfy({ $0.isNumber || $0 == "," }) { continue }
                if key == "model", stated.value.hasSuffix("AP"), !stated.value.contains(",") { continue }
                return stated.value
            }
        }
        return nil
    }

    /// A run-together model with its words set apart: "Xbox Series X" from "XboxSeriesX".
    static func spaced(_ model: String) -> String {
        var out = ""
        for character in model {
            if character.isUppercase, out.last?.isLowercase == true { out.append(" ") }
            out.append(character)
        }
        return out
    }

    /// The device's own part of a network name: "porch-cam" from "porch-cam.lan".
    static func label(_ name: String) -> String { name.split(separator: ".").first.map(String.init) ?? name }

    /// The words in a name, lowercased: whole pieces, the parts of mixedCase pieces, and each run of
    /// letters or of digits whatever its case, so "iPhone13" gives "iphone" as well as "i" and "phone".
    static func words(in name: String) -> Set<String> {
        // Whose it is says nothing about what it is or who made it: "Cam’s iPhone" is a phone.
        let name = name.split(separator: " ").filter { piece in
            let lowered = piece.lowercased()
            return !(lowered.hasSuffix("\u{2019}s") || lowered.hasSuffix("'s"))
        }.joined(separator: " ")
        var result: Set<String> = []
        for piece in name.split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
            result.insert(piece.lowercased())
            var part = ""
            var run = ""
            var previous: Character?
            for character in piece {
                if let previous {
                    if previous.isLetter != character.isLetter {
                        result.insert(part.lowercased())
                        result.insert(run.lowercased())
                        part = ""
                        run = ""
                    } else if previous.isLowercase && character.isUppercase {
                        result.insert(part.lowercased())
                        part = ""
                    }
                }
                part.append(character)
                run.append(character)
                previous = character
            }
            result.insert(part.lowercased())
            result.insert(run.lowercased())
        }
        return result
    }

    private static func readable(_ name: String) -> String {
        name.split(whereSeparator: { "_-?\u{FFFD}".contains($0) || $0.isWhitespace }).joined(separator: " ")
    }

    /// Serial numbers and random identifiers are not names: a long run of hex digits, a shorter one
    /// where digits and letters alternate, or a long unbroken string that keeps changing case.
    static func looksLikeIdentifier(_ name: String) -> Bool {
        var run = 0
        for character in name {
            if character.isHexDigit {
                run += 1
                if run >= 12 { return true }
            } else if character != "-" && character != ":" {
                run = 0
            }
        }
        for piece in name.split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
            var swaps = 0
            var rises = 0
            var previous: Character?
            for character in piece {
                if let previous {
                    if previous.isNumber != character.isNumber { swaps += 1 }
                    if previous.isLowercase, character.isUppercase { rises += 1 }
                }
                previous = character
            }
            if piece.count >= 8, swaps >= 3, piece.allSatisfy(\.isHexDigit) { return true }
            if piece.count >= 20, rises >= 6 { return true }
        }
        return false
    }
}

/// Evidence with the lookups the rules need.
struct Facts {
    let evidence: [Evidence]

    init(_ evidence: [Evidence]) { self.evidence = evidence }

    func values(_ source: EvidenceSource, _ key: String) -> [Evidence] {
        evidence.filter { $0.source == source && $0.key == key }
    }

    func text(_ key: String) -> [Evidence] { values(.bonjour, "text.\(key)") }

    /// A Home Assistant server. What it passes on to HomeKit and to music apps describes other things.
    var isHomeAssistant: Bool { service("_home-assistant._tcp") != nil }

    func service(_ types: String...) -> Evidence? {
        values(.bonjour, "type").first { types.contains($0.value.lowercased()) }
    }

    func deviceType(containing part: String) -> Evidence? {
        values(.upnp, "deviceType").first { $0.value.localizedCaseInsensitiveContains(part) }
    }

    /// Every name the device goes by, with the words in each, most trustworthy first.
    var names: [(evidence: Evidence, words: Set<String>)] {
        let router = values(.routerName, "name").map { ($0, Naming.words(in: Naming.label($0.value))) }
        let hosts = values(.bonjour, "host").map { ($0, Naming.words(in: Naming.label($0.value))) }
        let announced = (text("fn") + values(.upnp, "friendlyName") + values(.bonjour, "name")).map { ($0, Naming.words(in: $0.value)) }
        return router + announced + hosts
    }
}

/// Apple devices state a model identifier such as "AppleTV14,1".
enum AppleModels {
    static func identifier(in facts: Facts) -> Evidence? {
        for key in ["model", "am", "rpMd"] {
            if let match = facts.text(key).first(where: { kind(of: $0.value) != nil || isUndecidedMac($0.value) }) { return match }
        }
        return nil
    }

    static func kind(of model: String) -> DeviceKind? {
        let prefixes: [(String, DeviceKind)] = [
            ("AppleTV", .setTopBox), ("AudioAccessory", .speaker), ("MacBook", .laptop), ("iMac", .desktop),
            ("Macmini", .desktop), ("MacPro", .desktop), ("iPhone", .phone), ("iPad", .tablet), ("Watch", .watch),
        ]
        return prefixes.first { model.hasPrefix($0.0) }?.1
    }

    /// "Mac15,10" names a Mac without saying whether it is a laptop.
    static func isUndecidedMac(_ model: String) -> Bool {
        model.hasPrefix("Mac") && model.dropFirst(3).first?.isNumber == true
    }
}
