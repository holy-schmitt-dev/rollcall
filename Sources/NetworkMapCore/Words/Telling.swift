import Foundation

/// A writer's answer as it arrived, before anything has checked it.
public struct RawTelling: Sendable, Equatable {
    public var sentences: String
    public var kind: String?
    public var used: [Int]
    /// The words from the facts the writer says told it what kind of thing this is.
    public var because: String?

    public init(sentences: String, kind: String? = nil, used: [Int] = [], because: String? = nil) {
        self.sentences = sentences
        self.kind = kind
        self.used = used
        self.because = because
    }
}

/// A description of one device that passed the check: safe to show.
public struct Telling: Sendable, Codable, Equatable {
    /// The writer's sentences. Empty when what it gave is a guess at the kind: the app words a guess itself.
    public let sentences: String
    /// What the writer thinks the device is. Only ever set when the rules could not say.
    public let kind: DeviceKind?
    /// The device's own words the writer pointed at for that, when the kind's name is not among them.
    public let because: String?
    /// The numbers of the brief's lines the writer says it used.
    public let used: [Int]
    /// Who wrote it, as shown to the user.
    public let writer: String

    public init(sentences: String, kind: DeviceKind?, used: [Int], writer: String, because: String? = nil) {
        self.sentences = sentences
        self.kind = kind
        self.because = because
        self.used = used
        self.writer = writer
    }
}

/// Something that can put a device's brief into words: Apple's on-device model, or a model server nearby.
public protocol DeviceWriter: Sendable {
    /// Tells one writer from another in the cache.
    var id: String { get }
    /// Its name as shown to the user.
    var label: String { get }
    func tell(_ brief: DeviceBrief) async throws -> RawTelling
}

/// The gate between a model and the screen. A model rewords facts; it does not get to add any.
public enum TellingCheck {
    static let longest = 320
    /// Plain words a sentence may use whatever the device said. They join facts together and add none:
    /// no counts, no sizes, no opinions, nothing a device can do.
    private static let glue: Set<String> = [
        "a", "an", "the", "this", "that", "these", "those", "it", "its", "itself", "is", "are", "was", "be", "been", "being",
        "has", "have", "had", "having", "can", "do", "does", "not", "no",
        "and", "or", "but", "so", "as", "at", "by", "for", "from", "in", "into", "of", "off", "on", "onto", "out", "over",
        "through", "to", "up", "via", "with", "within", "without", "across", "around", "about", "between", "back", "than",
        "then", "if", "when", "where", "while", "which", "who", "whose", "what", "how",
        "you", "your", "yours", "they", "them", "their", "there", "here",
        "called", "named", "known", "made", "own", "other", "others", "another", "also", "too", "both", "each", "any", "all",
        "some", "more", "only", "just", "such", "like", "same",
        "device", "devices", "thing", "things", "network", "app", "apps", "name", "names", "model", "maker", "kind", "type",
        "wifi", "wi", "fi",
        "use", "uses", "used", "using", "let", "lets", "letting", "allow", "allows", "allowing", "work", "works", "working",
        "run", "runs", "running", "go", "goes", "going", "give", "gives", "giving", "show", "shows", "showing", "help",
        "helps", "make", "makes", "making", "take", "takes", "taking", "offer", "offers", "offering", "get", "gets", "come",
        "comes", "say", "says", "said", "announce", "announces", "call", "calls",
    ]
    /// Everyday words for a kind the rules or the owner settled on.
    private static let alsoCalled: [DeviceKind: Set<String>] = [.television: ["tv"], .laptop: ["computer"], .desktop: ["computer"]]
    /// Judgements the facts cannot support: the brief says nothing about speed or safety.
    private static let judgements: Set<String> = [
        "quick", "quickly", "fast", "slow", "slowly", "secure", "securely", "safe", "safely", "unsafe", "vulnerable", "hacked",
        "responds", "responsive",
    ]

    public static func accept(_ raw: RawTelling, for brief: DeviceBrief, writer: String) -> Telling? {
        var used: [Int] = []
        for number in raw.used where (1...brief.lines.count).contains(number) && !used.contains(number) { used.append(number) }

        // A guess at what an unidentified device is gets worded by the app ("Probably a…"), so the writer's
        // sentences are neither kept nor judged: the guess stands or falls on its own evidence.
        if brief.knownKind == .unknown, let guess = guess(raw, for: brief) {
            return Telling(sentences: "", kind: guess.kind, used: used, writer: writer, because: guess.because)
        }

        // What the rules only guessed at keeps the app's own sentence, with its "Probably".
        if brief.isGuess { return nil }

        let whole = raw.sentences.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !whole.isEmpty, whole.count <= longest else { return nil }
        let text = firstTwoSentences(of: whole)

        // Every word has to be one the facts hold (in any of its everyday forms) or plain glue. A model
        // that adds a word of its own, whatever the word, has added something the device never said.
        let factWords = brief.lines.flatMap(words)
        let known = Set(factWords)
        let stems = Set(factWords.map(stem))
        var pairs: Set<String> = []
        for line in brief.lines {
            let inLine = words(line)
            for index in inLine.indices.dropLast() { pairs.insert(inLine[index] + " " + inLine[index + 1]) }
        }
        let identity = Set(brief.lines.filter { !$0.hasPrefix("It offers:") }.flatMap(words))
        let extra = alsoCalled[brief.knownKind] ?? []
        let spoken = words(text)
        for (index, word) in spoken.enumerated() {
            if judgements.contains(word) { return nil }
            if word.contains(where: \.isNumber) {
                // A number counts only as the device gave it: "65" is not in "QN65S90C".
                if !known.contains(word) { return nil }
            } else if MakerResolver.isBrandWord(word), !identity.contains(word) {
                // A brand the device only mentions ("Google Cast") may be repeated in that phrase, not worn as its maker.
                guard index + 1 < spoken.count, pairs.contains(word + " " + spoken[index + 1]) else { return nil }
            } else if !(known.contains(word) || glue.contains(word) || extra.contains(word) || stems.contains(stem(word))) {
                return nil
            }
        }

        // What a device offers is something the owner does with it ("send video or sound to it"). With the
        // device doing it instead, the sentence says the opposite of the fact.
        let verbs = ownersVerbs(in: brief)
        if !verbs.isEmpty {
            for sentence in sentences(of: text) {
                let said = words(sentence)
                for (index, word) in said.enumerated() where verbs.contains(word) && !said[..<index].contains("you") { return nil }
            }
        }

        if brief.knownKind == .unknown {
            // Nothing is said about what it is that the device's own words do not back.
            let said = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            for other in DeviceKind.choices where !backs(other, brief) {
                let noun = other.noun.split(separator: " ").map(String.init)
                if said.indices.contains(where: { said[$0...].starts(with: noun) }) { return nil }
            }
            // With nothing recognised, a bare name gets no sentences: the app's own wording says as much.
            if !brief.hasDetail { return nil }
        }
        // The app's own sentence starts with what the device is. One that opens like a form reads worse than that.
        if formOpeners.contains(where: text.lowercased().hasPrefix) { return nil }
        return Telling(sentences: text, kind: nil, used: used, writer: writer)
    }

    /// What a device is comes from the device. A writer's idea of an unidentified one is taken only when
    /// the device's own words name that kind, or when the writer points at the words in its name or model
    /// that gave it away. Either way it is shown as a guess.
    private static func guess(_ raw: RawTelling, for brief: DeviceBrief) -> (kind: DeviceKind, because: String?)? {
        let stated = raw.kind?.trimmingCharacters(in: .whitespaces).lowercased()
        guard let named = DeviceKind.choices.first(where: { $0.noun == stated || $0.rawValue.lowercased() == stated }) else { return nil }
        if backs(named, brief) { return (named, nil) }
        if !needsItsOwnWord.contains(named), let pointed = pointed(raw.because, in: brief) { return (named, pointed) }
        return nil
    }

    /// Words in a kind's name that are too general to show what a thing is.
    private static let generalWords: Set<String> = [
        "smart", "home", "robot", "computer", "door", "opener", "streaming", "light", "games", "or", "box", "drive",
    ]

    /// Openings that do not say what the device is: a form's ("This device…"), or straight to what you can do with it.
    private static let formOpeners = ["this device", "the device", "it is ", "this is ", "you "]

    /// Kinds a name cannot give away: weak models fall back on these, so they need the device's own word.
    private static let needsItsOwnWord: Set<DeviceKind> = [.hub, .router, .sensor, .storage]

    /// The words a writer pointed at, when every one of them is the device's own and they are more than a number.
    private static func pointed(_ because: String?, in brief: DeviceBrief) -> String? {
        guard let because = because?.trimmingCharacters(in: .whitespacesAndNewlines), !because.isEmpty, because.count <= 60 else { return nil }
        let words = because.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !words.isEmpty, words.allSatisfy(brief.ownWords.contains),
              words.contains(where: { $0.count >= 3 && $0.contains(where: \.isLetter) })
        else { return nil }
        return because
    }

    /// Whether the device's own words (its model, its names, its description) hold a word for this kind.
    static func backs(_ kind: DeviceKind, _ brief: DeviceBrief) -> Bool {
        let telling = Set(kind.noun.split(separator: " ").map(String.init)).subtracting(generalWords)
        return !telling.isDisjoint(with: brief.ownWords)
    }

    /// The words of a line or a sentence, in lower case, without the "'s" of a possessive.
    static func words(_ text: String) -> [String] {
        var plain = text.lowercased()
        for ending in ["\u{2019}s", "'s"] { plain = plain.replacingOccurrences(of: ending, with: "") }
        return plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// A word without its everyday endings, so "plays", "played" and "playing" are the fact "play", and
    /// "shares" is the fact "sharing". Only ever used to compare a sentence's word with a fact's.
    static func stem(_ word: String) -> String {
        var stem = word
        for ending in ["ing", "ed", "es", "s"] where stem.hasSuffix(ending) && stem.count - ending.count >= 3 {
            stem.removeLast(ending.count)
            break
        }
        if stem.count >= 4, stem.hasSuffix("e") { stem.removeLast() }
        if stem.count >= 4, let last = stem.last, !"aeiou".contains(last), stem.dropLast().last == last { stem.removeLast() }
        return stem
    }

    /// The verb of each thing the device offers that is worded as something to do: "AirPlay: play video or
    /// sound to it" gives "play". An offer that only names a thing ("a disk that Macs can back up to") gives none.
    static func ownersVerbs(in brief: DeviceBrief) -> Set<String> {
        var verbs: Set<String> = []
        for line in brief.lines where line.hasPrefix("It offers: ") {
            let offer = line.dropFirst("It offers: ".count)
            guard let colon = offer.range(of: ": "), let first = words(String(offer[colon.upperBound...])).first,
                  !["a", "an", "the", "its"].contains(first)
            else { continue }
            verbs.insert(first)
        }
        return verbs
    }

    private static func sentences(of text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var previous: Character?
        for character in text {
            if let previous, ".!?".contains(previous), character == " " {
                result.append(current)
                current = ""
            }
            current.append(character)
            previous = character
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { result.append(current) }
        return result
    }

    private static func firstTwoSentences(of text: String) -> String {
        var ends = 0
        var previous: Character?
        for index in text.indices {
            let character = text[index]
            if let previous, ".!?".contains(previous), character == " " {
                ends += 1
                if ends == 2 { return String(text[..<index]) }
            }
            previous = character
        }
        return text
    }
}

extension Telling {
    /// The devices as they are shown: one the rules could not identify, and the owner has not set, takes
    /// the writer's kind, marked as a guess. Nothing else about a device is the writer's to change.
    public static func dress(_ devices: [Device], with tellings: [String: Telling]) -> [Device] {
        devices.map { device in
            guard device.kind == .unknown, device.userKind == nil, let kind = tellings[device.id]?.kind else { return device }
            var dressed = device
            dressed.kind = kind
            dressed.kindIsGuess = true
            return dressed
        }
    }
}
