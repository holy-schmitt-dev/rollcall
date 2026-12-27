import AppKit
import NetworkMapCore

/// Shows the whole app, Settings included, in the owner's choice of light or dark.
@MainActor enum Appearance {
    /// Where Settings keeps the choice.
    static let key = "appearance"

    static func apply(_ choice: AppearanceChoice) {
        switch choice {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    static func applySaved() {
        apply(AppearanceChoice(saved: UserDefaults.standard.string(forKey: key)))
    }
}
