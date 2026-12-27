/// Kasa smart-home gear goes by its model number on the network ("KS225", "HS103"), and the number says
/// what it is: plugs, wall switches and bulbs each have their own series.
enum Kasa {
    /// What a device is when its whole name is a Kasa model number; nil for any other name.
    static func kind(ofName name: String) -> DeviceKind? {
        let name = name.lowercased()
        guard name.count >= 4, name.count <= 6, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        let series = String(name.prefix(2))
        var rest = name.dropFirst(2)
        if let last = rest.last, last.isLetter { rest = rest.dropLast() }
        guard (2...3).contains(rest.count), rest.allSatisfy(\.isNumber), let first = rest.first else { return nil }
        switch series {
        case "hs": return first == "2" && rest.count == 3 ? .lightSwitch : .plug
        case "kp", "ep": return .plug
        case "ks": return .lightSwitch
        case "kl": return .bulb
        default: return nil
        }
    }
}
