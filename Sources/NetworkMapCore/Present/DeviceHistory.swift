import Foundation

/// How long something took, in plain words: "45 minutes", "2 hours", "3 days".
enum Spans {
    static func words(_ seconds: TimeInterval) -> String {
        func count(_ value: Int, _ unit: String) -> String { "\(value) \(unit)\(value == 1 ? "" : "s")" }
        switch seconds {
        case ..<5400: return count(max(1, Int((seconds / 60).rounded())), "minute")
        case ..<129_600: return count(Int((seconds / 3600).rounded()), "hour")
        default: return count(Int((seconds / 86_400).rounded()), "day")
        }
    }
}

/// One device's history, worded for the detail panel: its latest comings and goings and the last two weeks day by day.
public struct DeviceHistory: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public let kind: PresenceLog.Event.Kind
        public let when: String
        public let what: String
    }

    public struct Mark: Sendable, Equatable {
        public let state: PresenceLog.Day
        /// What the day was, for a tooltip and for VoiceOver: "Fri, Jan 15: here".
        public let label: String
        public let isToday: Bool
    }

    /// How many days the strip shows.
    public static let span = 14

    /// The latest first, four at most.
    public let lines: [Line]
    /// The last two weeks, oldest first.
    public let days: [Mark]
    public let caveat: String?

    public var isEmpty: Bool { lines.isEmpty }
    public var hasUnwatchedDays: Bool { days.contains { $0.state == .unwatched } }

    public init(for device: Device, in log: PresenceLog, at now: Date, calendar: Calendar = .current, locale: Locale = .current) {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        lines = log.events(for: device.id).prefix(4).map { event in
            Line(kind: event.kind, when: Self.when(event.at, now, calendar, style), what: Self.what(event))
        }
        let states = log.attendance(for: device.id, days: Self.span, until: now, calendar: calendar)
        days = states.enumerated().map { index, state in
            let date = calendar.date(byAdding: .day, value: index - (Self.span - 1), to: now) ?? now
            let day = date.formatted(style.weekday(.abbreviated)) + ", " + date.formatted(style.month(.abbreviated).day())
            let word = switch state {
            case .here: "here"
            case .away: "not seen"
            case .unwatched: "Roll Call was not open"
            }
            return Mark(state: state, label: day + ": " + word, isToday: index == Self.span - 1)
        }
        caveat = device.id.hasPrefix("ip:")
            ? "The app knows this device only by its address, so this is the history of whatever held that address." : nil
    }

    private static func what(_ event: PresenceLog.Event) -> String {
        switch event.kind {
        case .first: "First seen"
        case .left: "Went quiet"
        case .back: "Came back after \(Spans.words(event.at.timeIntervalSince(event.since ?? event.at))) away"
        }
    }

    private static func when(_ date: Date, _ now: Date, _ calendar: Calendar, _ style: Date.FormatStyle) -> String {
        let time = date.formatted(style.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return "Today, " + time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday, " + time
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return date.formatted(style.month(.abbreviated).day()) + ", " + time
        }
        return date.formatted(style.month(.abbreviated).day().year())
    }
}
