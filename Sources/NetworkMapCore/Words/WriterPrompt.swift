import Foundation

/// What every writer is told, and how an answer that came back as text is read.
public enum WriterPrompt {
    public static let instructions: String = """
        You describe one device on a home network to the person who owns the network. You are given a short \
        numbered list of facts the device announced about itself.

        Write one or two short sentences. Start with a plain phrase for what the device is: its maker, its model \
        and the kind of thing it is, as far as the facts say, and the name it goes by. If the facts list things it \
        offers, add a second sentence on what the owner can do with it, in everyday words. The things it offers \
        are done by the owner, to the device: write that second sentence as "You can …", never with the device \
        doing them. The first sentence always says what the device is, and never starts with "You".

        Use only the facts. Never add a number, a brand, a room, a date or a person that is not in the facts. \
        Say nothing about speed, safety, security, addresses or ports. Do not start with "It is", "This is", \
        "This device" or "The device". Do not repeat the labels of the facts. When the facts do not say what the \
        device is, do not guess: say what little is known.

        Also say what kind of thing it is. Choose one of: \(DeviceKind.choices.map(\.noun).joined(separator: ", ")). \
        Answer "not known" unless the facts say which it is, or a name or model in them plainly belongs to one \
        kind of product. Then give the few words from the facts that told you, exactly as they are written there; \
        leave that empty when the kind is not known.

        Also give the numbers of the facts you used.
        """

    /// Changes whenever the instructions or the rules an answer is held to change, so old answers are asked for again.
    public static let stamp: String = Stamp.of(instructions + answerShape + "check 7")

    /// Added for writers that answer in text: the shape the answer has to take.
    public static let answerShape: String = """
        Answer with JSON only, in this shape: {"sentences": "…", "kind": "…", "because": "…", "used": [1, 2]}
        """

    public static func question(_ brief: DeviceBrief) -> String {
        "The facts:\n\(brief.text)"
    }

    /// Reads an answer written as JSON, with or without a code fence or words around it.
    public static func parse(_ reply: String) -> RawTelling? {
        guard let open = reply.firstIndex(of: "{"), let close = reply.lastIndex(of: "}"), open < close,
              let object = try? JSONSerialization.jsonObject(with: Data(reply[open...close].utf8)) as? [String: Any],
              let sentences = object["sentences"] as? String, !sentences.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        let used = (object["used"] as? [Any] ?? []).compactMap { entry -> Int? in
            guard let number = entry as? NSNumber, !(entry is String) else { return nil }
            return number.intValue
        }
        return RawTelling(sentences: sentences, kind: object["kind"] as? String, used: used, because: object["because"] as? String)
    }
}
