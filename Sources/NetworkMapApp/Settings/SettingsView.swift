import NetworkMapCore
import SwiftUI

/// The groups of settings, in the order the sidebar lists them.
///
/// To add a group: add a case here with its title and symbol, write its page as a `SettingsPage`
/// (see `AppearanceSettings` for the shortest one), and return that page from `SettingsView.page`.
/// The raw values are saved as the pane last open: never change them.
enum SettingsPane: String, CaseIterable, Identifiable {
    case descriptions, appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .descriptions: "Descriptions"
        case .appearance: "Appearance"
        }
    }

    var symbol: String {
        switch self {
        case .descriptions: "text.bubble"
        case .appearance: "circle.lefthalf.filled"
        }
    }
}

/// Settings: ⌘, or the gear in the main window. A sidebar of groups, and the chosen group's page beside it.
struct SettingsView: View {
    static let size = CGSize(width: 760, height: 560)

    let model: ScanModel
    @AppStorage("settingsPane") private var saved = SettingsPane.descriptions.rawValue

    private var pane: SettingsPane { SettingsPane(rawValue: saved) ?? .descriptions }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.line).frame(width: 1)
            ScrollView {
                page
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.paper)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    @ViewBuilder private var page: some View {
        switch pane {
        case .descriptions: DescriptionsSettings(model: model)
        case .appearance: AppearanceSettings()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(text: "Settings", accent: true)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            ForEach(SettingsPane.allCases) { item in
                let on = item == pane
                Button {
                    saved = item.rawValue
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(on ? Theme.accent : Theme.muted)
                            .frame(width: 20)
                        Text(item.title).font(.system(size: 13.5, weight: on ? .semibold : .regular))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(on ? Theme.ink : Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(on ? Theme.card : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Theme.line : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Text("Roll Call \(Self.version)")
                .font(Theme.mono(11))
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 10)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 24)
        .frame(width: 200, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.panel)
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
