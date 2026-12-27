import SwiftUI

/// One group's page in Settings: what it is about, then its settings.
struct SettingsPage<Content: View>: View {
    let eyebrow: String
    let title: String
    let blurb: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: eyebrow, accent: true)
                Text(title)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(blurb)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 4)
            content()
        }
    }
}

/// One choice among several: a radio, a title and a line about it, with room for more when it is the one chosen.
struct SettingsChoice<Extra: View>: View {
    private let title: String
    private let detail: String
    private let on: Bool
    private let pick: () -> Void
    private let extra: Extra

    init(title: String, detail: String, on: Bool, pick: @escaping () -> Void, @ViewBuilder extra: () -> Extra) {
        self.title = title
        self.detail = detail
        self.on = on
        self.pick = pick
        self.extra = extra()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: pick) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        Circle().strokeBorder(on ? Theme.accent : Theme.line, lineWidth: 1.5).frame(width: 18, height: 18)
                        if on { Circle().fill(Theme.accent).frame(width: 9, height: 9) }
                    }
                    .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text(detail).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            if on, !(extra is EmptyView) { extra.padding(.leading, 30) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(on ? Theme.card : Theme.panel.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Theme.accent.opacity(0.7) : Theme.line))
    }
}

extension SettingsChoice where Extra == EmptyView {
    init(title: String, detail: String, on: Bool, pick: @escaping () -> Void) {
        self.init(title: title, detail: detail, on: on, pick: pick) { EmptyView() }
    }
}

/// A quiet line under a page's settings.
struct SettingsFootnote: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }
}
