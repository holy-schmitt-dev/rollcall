/// The name on the small tag above a picked machine.
public enum NameTag {
    /// A name short enough for the tag: a long one is cut and ends in an ellipsis.
    public static func short(_ name: String, limit: Int = 28) -> String {
        guard name.count > limit else { return name }
        var kept = String(name.prefix(limit - 1))
        while kept.last?.isWhitespace == true { kept.removeLast() }
        return kept + "\u{2026}"
    }
}

extension DeviceKind {
    /// What people call this kind of thing when a maker is known: an Apple phone is an iPhone.
    public func called(by maker: String?) -> String {
        switch (maker, self) {
        case ("Apple"?, .phone): "iPhone"
        case ("Apple"?, .tablet): "iPad"
        case ("Apple"?, .speaker): "HomePod"
        case ("Apple"?, .setTopBox): "Apple TV"
        case ("Apple"?, .watch): "Apple Watch"
        case ("Apple"?, .laptop): "MacBook"
        case ("Apple"?, .desktop): "Mac"
        case ("Microsoft"?, .console): "Xbox"
        case ("Sony"?, .console): "PlayStation"
        case ("Home Assistant"?, .hub): "Home Assistant server"
        case (let maker?, _): "\(maker) \(noun)"
        case (nil, _): noun
        }
    }
}
