/// What one device announced about itself, as short numbered facts a model can read. It holds nothing
/// about where the device is or how it is doing right now (no address, identifier, reply time or status),
/// so the same evidence always makes the same brief.
public struct DeviceBrief: Sendable, Equatable {
    public let lines: [String]
    /// The owner's choice of kind, else the rules'; `.unknown` when neither says.
    public let knownKind: DeviceKind
    /// True when what it is is the rules' guess (an open port, a word in its name), not something the
    /// device said or the owner chose. The app words a guess itself, with its "Probably".
    public let isGuess: Bool
    /// Whether the device said more than a name: a model, a description or something it offers.
    public let hasDetail: Bool
    /// True when there is detail to put into words, or when nothing has identified the device and it has
    /// a name a writer might recognise. Otherwise the app's own sentence already says everything.
    public let isWorthAsking: Bool
    /// The words of its model, its names and its description, in lower case: what the device says of itself.
    public let ownWords: Set<String>

    public init(_ device: Device) {
        let kind = device.effectiveKind
        knownKind = kind
        isGuess = kind != .unknown && device.kindIsGuess && device.userKind == nil
        var lines: [String] = []
        if kind == .unknown {
            lines.append("What it is: not known")
        } else if device.kindIsGuess, device.userKind == nil {
            lines.append("What it is: probably \("aeiou".contains(kind.noun.prefix(1)) ? "an" : "a") \(kind.noun)")
        } else {
            lines.append("What it is: \(kind.noun)")
        }
        var own: [String] = []
        func add(_ label: String, _ value: String?, isOwn: Bool = true) -> Bool {
            guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return false }
            lines.append("\(label): \(value)")
            if isOwn { own.append(value) }
            return true
        }
        _ = add("Maker", device.maker, isOwn: false)
        let hasModel = add("Model", device.model)
        let named = add("Goes by", device.deviceName)
        let renamed = add("Owner calls it", device.userName)
        let description = device.evidence.first { $0.source == .upnp && $0.key == "modelDescription" }?.value
        let hasDescription = add("Described as", description)
        let offers = DeviceSummary.offers(of: device)
        for offer in offers {
            lines.append("It offers: \(offer.hasPrefix("A web page at") ? "A web page of its own" : offer)")
        }
        self.lines = lines
        hasDetail = hasModel || hasDescription || !offers.isEmpty
        isWorthAsking = !isGuess && (hasDetail || (kind == .unknown && (named || renamed)))
        ownWords = Set(own.flatMap { $0.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) })
    }

    /// The facts as the model is given them: "1. …", one to a line.
    public var text: String {
        lines.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }

    /// Sixteen hex digits that change when any fact does, and are the same on every launch.
    public var fingerprint: String { Stamp.of(lines.joined(separator: "\n")) }
}

/// A short, stable mark for a piece of text: the same text gives the same sixteen hex digits on every launch.
enum Stamp {
    static func of(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
