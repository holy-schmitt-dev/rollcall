import NetworkMapCore
import SwiftUI

/// Settings › Appearance: follow the Mac between light and dark, or keep to one.
struct AppearanceSettings: View {
    @AppStorage(Appearance.key) private var saved = AppearanceChoice.system.rawValue

    var body: some View {
        let chosen = AppearanceChoice(saved: saved)
        SettingsPage(
            eyebrow: "Appearance", title: "Light or dark",
            blurb: "Roll Call can follow the Mac between light and dark, or keep to one."
        ) {
            ForEach(AppearanceChoice.allCases, id: \.self) { choice in
                SettingsChoice(title: choice.title, detail: choice.detail, on: choice == chosen) {
                    saved = choice.rawValue
                    Appearance.apply(choice)
                }
            }
            SettingsFootnote(text: "Motion follows the Mac's Reduce Motion setting.")
        }
    }
}
