import NetworkMapCore
import SwiftUI

/// A device's history in the detail panel: the last two weeks day by day, then its latest comings and goings.
struct HistoryView: View {
    let history: DeviceHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "History")
            if history.isEmpty {
                Text("Nothing yet. Roll Call notes comings and goings while it is open.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                strip
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(history.lines.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle()
                                .fill(line.kind == .left ? Theme.muted.opacity(0.45) : Theme.good)
                                .frame(width: 7, height: 7)
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                            Text(line.what).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text(line.when).font(Theme.mono(11)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                }
                if let caveat = history.caveat {
                    Text(caveat).font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Fourteen days, oldest on the left: filled when the device was here, faint when it was not seen,
    /// and an empty dashed box when the app was not open to see.
    private var strip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(Array(history.days.enumerated()), id: \.offset) { _, day in
                    DayMark(state: day.state)
                        .frame(maxWidth: .infinity)
                        .frame(height: day.isToday ? 22 : 18)
                        .frame(height: 22, alignment: .bottom)
                        .help(day.label)
                        .accessibilityLabel(day.label)
                }
            }
            HStack(spacing: 12) {
                Text("2 weeks ago")
                Spacer(minLength: 4)
                key(.here, "here")
                key(.away, "not seen")
                if history.hasUnwatchedDays { key(.unwatched, "app closed") }
                Spacer(minLength: 4)
                Text("Today")
            }
            .font(Theme.mono(10))
            .foregroundStyle(Theme.muted)
        }
    }

    private func key(_ state: PresenceLog.Day, _ word: String) -> some View {
        HStack(spacing: 4) {
            DayMark(state: state).frame(width: 9, height: 9)
            Text(word)
        }
    }
}

private struct DayMark: View {
    let state: PresenceLog.Day

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        ZStack {
            switch state {
            case .here: shape.fill(Theme.good)
            case .away: shape.fill(Theme.muted.opacity(0.28))
            case .unwatched: shape.strokeBorder(Theme.muted.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
        }
    }
}
