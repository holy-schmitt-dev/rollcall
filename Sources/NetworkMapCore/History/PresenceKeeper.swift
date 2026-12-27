import Foundation

/// Keeps a network's history up to date from what the scan sees, look by look.
public struct PresenceKeeper: Sendable {
    /// Looks further apart than this mean the app was not looking in between: the Mac slept, the app paused.
    /// A whole pass of a large network can take a few minutes, and that is not a pause.
    public static let gap: TimeInterval = 300

    public private(set) var log: PresenceLog
    /// When this unbroken stretch of looking began.
    private var lookingSince: Date?
    private var lastLook: Date?

    public init(log: PresenceLog = PresenceLog()) {
        self.log = log
    }

    /// Takes in what the scan sees now. Sightings always count. `looking` says the app is asking every
    /// device whether it is there (a whole pass of the network has finished): only then can silence
    /// mean that a device has left.
    /// Returns true when a coming, a going or a new day was taken down, which is worth saving.
    @discardableResult
    public mutating func take(_ devices: [Device], looking: Bool, at now: Date, calendar: Calendar = .current) -> Bool {
        if let lastLook, now.timeIntervalSince(lastLook) > Self.gap { lookingSince = nil }
        lastLook = now
        if !looking { lookingSince = nil } else if lookingSince == nil { lookingSince = now }

        let before = log
        var latest = log.latest()
        let newDay = log.watch(PresenceLog.stamp(now, calendar))
        for device in devices where !device.id.isEmpty {
            let id = device.id
            if latest[id] == nil {
                let event = PresenceLog.Event(device: id, kind: .first, at: device.firstSeen, since: nil)
                log.add(event)
                latest[id] = event
            }
            log.mark(id, PresenceLog.stamp(device.firstSeen, calendar))
            log.hear(id, at: device.lastSeen, calendar: calendar)
            if let last = latest[id], last.kind == .left, device.lastSeen > last.at {
                let event = PresenceLog.Event(device: id, kind: .back, at: min(device.lastSeen, now), since: last.at)
                log.add(event)
                latest[id] = event
            }
        }
        // A leaving needs half an hour of looking with nothing heard, so a pause or a sleeping Mac
        // never makes the whole house leave at once.
        if let since = lookingSince, now.timeIntervalSince(since) >= PresenceLog.awayAfter {
            for (id, moment) in log.heard.sorted(by: { $0.key < $1.key })
            where now.timeIntervalSince(moment) >= PresenceLog.awayAfter && latest[id]?.kind != .left {
                log.add(PresenceLog.Event(device: id, kind: .left, at: moment, since: nil))
            }
        }
        if newDay { log.prune(at: now, calendar: calendar) }
        return !log.sameRecord(as: before)
    }

    public mutating func rekey(_ renamed: [String: String]) {
        log.rekey(renamed)
    }

    public mutating func forget(_ id: String) {
        log.forget(id)
    }
}
