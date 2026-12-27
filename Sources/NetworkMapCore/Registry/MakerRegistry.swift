import Foundation

/// Turns the first three octets of a hardware address into the name of the company that made the device.
/// The table ships inside the app, so this never needs the internet.
public struct MakerRegistry: Sendable {
    private let registrants: [String: String]
    private let brands: [(startsWith: String, brand: String)]

    /// - Parameters:
    ///   - makers: lines of `prefix<TAB>registrant`, prefix written like `d0:3f:27`.
    ///   - names: lines of `registrant-starts-with<TAB>brand`, for companies whose brand differs from their name.
    public init(makers: String, names: String) {
        var registrants: [String: String] = [:]
        for line in makers.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", maxSplits: 1)
            guard fields.count == 2 else { continue }
            registrants[fields[0].lowercased()] = String(fields[1])
        }
        self.registrants = registrants
        brands = names.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t", maxSplits: 1)
            return fields.count == 2 ? (fields[0].lowercased(), String(fields[1])) : nil
        }
    }

    public var prefixCount: Int { registrants.count }

    /// The brand a hardware address points to. A company that only made the radio inside is not it:
    /// see `partMaker(for:)`.
    public func maker(for address: HardwareAddress) -> String? {
        guard let registrant = registrant(for: address), !Self.makesRadios(registrant) else { return nil }
        return brand(stated: registrant)
    }

    /// Who made the device's radio, when its hardware address belongs to a company that makes Wi-Fi chips
    /// and modules for other brands' products. Its name is not the one on the box.
    public func partMaker(for address: HardwareAddress) -> String? {
        guard let registrant = registrant(for: address), Self.makesRadios(registrant) else { return nil }
        return brand(stated: registrant)
    }

    /// The company a hardware address is registered to. One registered as "Private" keeps its name to itself.
    private func registrant(for address: HardwareAddress) -> String? {
        guard !address.isPrivate, let registrant = registrants[address.prefix], registrant.lowercased() != "private" else { return nil }
        return registrant
    }

    /// The brand for a maker name a device states about itself: "Sony Corporation" becomes "Sony".
    public func brand(stated name: String) -> String {
        let lowered = name.lowercased()
        if let match = brands.first(where: { lowered.hasPrefix($0.startsWith) }) { return match.brand }
        return Self.tidy(name)
    }

    /// A brand this registry already has a spelling for, whatever case it was typed in: "wyze" is "Wyze".
    public func knownBrand(_ text: String) -> String? {
        let lowered = text.lowercased()
        return brands.first { $0.brand.lowercased() == lowered }?.brand
    }

    /// Companies that make Wi-Fi chips and radio modules, or build whole products, for other brands.
    private static let radioMakers = [
        "espressif", "tuya", "gaoshengda", "azurewave", "bilian", "ampak", "realtek", "murata manufacturing", "hon hai",
        "foxconn", "lite-on", "liteon", "wistron neweb", "universal global scientific", "quectel", "fn-link", "china dragon",
        "texas instruments", "cloud network technology", "chongqing fugui", "high-flying", "ai-link", "intel", "icomm",
        "pegatron", "compal", "beken", "bouffalo", "winner microelectronics", "nordic semiconductor", "microchip", "mediatek",
        "broadcom", "qualcomm", "silicon laboratories", "inventek", "u-blox", "telink", "longcheer",
    ]

    /// Whole words only: "Intel Corporate" makes radios, "Intelbras" is a brand of its own.
    static func makesRadios(_ registrant: String) -> Bool {
        let words = registrant.lowercased().split { " ,.()".contains($0) }.joined(separator: " ")
        return radioMakers.contains { " \(words) ".contains(" \($0) ") }
    }

    /// "Apple, Inc." becomes "Apple".
    public static func tidy(_ registrant: String) -> String {
        var words = registrant.split(separator: " ").map(String.init)
        while let last = words.last, words.count > 1, isSuffix(last) { words.removeLast() }
        return words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
    }

    /// "Inc.", "Ltd", and the run-together "Co.,LTD".
    private static func isSuffix(_ word: String) -> Bool {
        let trimmed = word.trimmingCharacters(in: CharacterSet(charactersIn: ".,")).lowercased()
        if suffixes.contains(trimmed) { return true }
        let pieces = trimmed.split { ".,".contains($0) }.map(String.init)
        return pieces.count > 1 && pieces.allSatisfy(suffixes.contains)
    }

    private static let suffixes: Set<String> = [
        "inc", "incorporated", "corporation", "corp", "co", "company", "ltd", "limited", "llc", "gmbh", "ag",
        "sa", "s.a", "bv", "b.v", "plc", "oy", "ab", "kg", "pte", "pty",
    ]

    public static let bundled: MakerRegistry = {
        func text(_ name: String) -> String {
            guard let url = Bundle.module.url(forResource: name, withExtension: "tsv"),
                  let text = try? String(contentsOf: url, encoding: .utf8)
            else { return "" }
            return text
        }
        return MakerRegistry(makers: text("makers"), names: text("maker-names"))
    }()
}
