import Foundation

/// The comings and goings the app has seen on one network, and the days each device was there.
/// It only knows about the time the app was open and looking.
public struct PresenceLog: Codable, Sendable, Equatable {
    public struct Event: Codable, Sendable, Equatable {
        public enum Kind: String, Codable, Sendable {
            case first, left, back
        }

        public var device: String
        public var kind: Kind
        /// When it happened. For a leaving, the last time the device was heard from.
        public var at: Date
        /// For a return: when the device was last heard from before it went.
        public var since: Date?

        public init(device: String, kind: Kind, at: Date, since: Date?) {
            self.device = device
            self.kind = kind
            self.at = at
            self.since = since
        }
    }

    /// One day in a device's record.
    public enum Day: Sendable, Equatable {
        /// The device was heard from that day.
        case here
        /// The app looked that day and did not hear from it.
        case away
        /// The app did not look that day, so nobody knows.
        case unwatched
    }

    /// Nothing heard from a device for this long, while the app was looking, and it has left.
    public static let awayAfter: TimeInterval = 30 * 60
    /// Comings and goings older than this are dropped. A first sighting is kept.
    public static let keepEvents: TimeInterval = 180 * 86_400
    /// How many days of who-was-here are kept.
    public static let keepDays = 60
    /// A device not heard from for this long is forgotten altogether.
    public static let forgetAfter: TimeInterval = 400 * 86_400

    private var version = 1
    /// In the order the app took them down.
    public private(set) var events: [Event] = []
    /// The days each device was heard from, as year-month-day, oldest first.
    private var days: [String: [String]] = [:]
    /// The days the app looked at this network.
    private var watched: [String] = []
    /// When each device was last heard from.
    private(set) var heard: [String: Date] = [:]

    public init() {}

    /// A device's comings and goings, the latest first.
    public func events(for id: String) -> [Event] {
        events.enumerated().filter { $0.element.device == id }
            .sorted { $0.element.at != $1.element.at ? $0.element.at > $1.element.at : $0.offset > $1.offset }
            .map(\.element)
    }

    /// The last thing taken down for each device.
    func latest() -> [String: Event] {
        var result: [String: Event] = [:]
        for event in events { result[event.device] = event }
        return result
    }

    /// The last `count` days up to `now`, oldest first.
    public func attendance(for id: String, days count: Int, until now: Date, calendar: Calendar) -> [Day] {
        let here = Set(days[id] ?? []), looked = Set(watched)
        return (0..<count).reversed().map { back in
            let day = Self.stamp(calendar.date(byAdding: .day, value: -back, to: now) ?? now, calendar)
            return here.contains(day) ? .here : looked.contains(day) ? .away : .unwatched
        }
    }

    /// Devices that came back at or after `since` from an absence of at least `awayAtLeast`, and have not
    /// left again, with how long each was gone.
    public func returns(since: Date, awayAtLeast: TimeInterval) -> [String: TimeInterval] {
        latest().compactMapValues { event in
            guard event.kind == .back, event.at >= since, let before = event.since else { return nil }
            let away = event.at.timeIntervalSince(before)
            return away >= awayAtLeast ? away : nil
        }
    }

    static func stamp(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    mutating func add(_ event: Event) {
        events.append(event)
    }

    /// Notes that the app looked on this day. True when the day is a new one.
    mutating func watch(_ day: String) -> Bool {
        guard !watched.contains(day) else { return false }
        watched.append(day)
        watched.sort()
        return true
    }

    /// Notes when a device was heard from.
    mutating func hear(_ id: String, at moment: Date, calendar: Calendar) {
        heard[id] = max(heard[id] ?? .distantPast, moment)
        mark(id, Self.stamp(moment, calendar))
    }

    mutating func mark(_ id: String, _ day: String) {
        guard days[id]?.contains(day) != true else { return }
        days[id, default: []].append(day)
        days[id]?.sort()
    }

    /// Carries a device's history over to the identity it now goes by.
    public mutating func rekey(_ renamed: [String: String]) {
        for (old, new) in renamed where old != new {
            for index in events.indices where events[index].device == old { events[index].device = new }
            if let moved = days.removeValue(forKey: old) { days[new] = Array(Set(days[new] ?? []).union(moved)).sorted() }
            if let moment = heard.removeValue(forKey: old) { heard[new] = max(heard[new] ?? .distantPast, moment) }
        }
    }

    public mutating func forget(_ id: String) {
        events.removeAll { $0.device == id }
        days[id] = nil
        heard[id] = nil
    }

    /// Drops what is too old to matter.
    mutating func prune(at now: Date, calendar: Calendar) {
        for (id, moment) in heard where now.timeIntervalSince(moment) > Self.forgetAfter { forget(id) }
        events.removeAll { $0.kind != .first && now.timeIntervalSince($0.at) > Self.keepEvents }
        let oldest = Self.stamp(calendar.date(byAdding: .day, value: -Self.keepDays, to: now) ?? now, calendar)
        watched.removeAll { $0 < oldest }
        days = days.compactMapValues { kept in
            let recent = kept.filter { $0 >= oldest }
            return recent.isEmpty ? nil : recent
        }
    }

    /// Whether two logs would save differently in what matters: comings, goings and days.
    func sameRecord(as other: PresenceLog) -> Bool {
        events == other.events && days == other.days && watched == other.watched
    }
}
