/// The owner's choice of light or dark, made in Settings. The raw values are what is saved: never change them.
public enum AppearanceChoice: String, CaseIterable, Sendable {
    case system, light, dark

    /// What was saved, or following the Mac when nothing was, or when what was saved is not a choice.
    public init(saved: String?) {
        self = saved.flatMap(AppearanceChoice.init(rawValue:)) ?? .system
    }

    public var title: String {
        switch self {
        case .system: "Match this Mac"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    public var detail: String {
        switch self {
        case .system: "Light or dark, whichever the Mac is set to."
        case .light: "Cream paper and beige machines, always."
        case .dark: "A navy desk with the screens glowing, always."
        }
    }
}
