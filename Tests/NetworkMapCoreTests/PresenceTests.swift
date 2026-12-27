import Foundation
import Testing
@testable import NetworkMapCore

@Suite struct PresenceTests {
    /// 2027-01-15 08:00 UTC.
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func at(_ minutes: Double) -> Date { Self.start.addingTimeInterval(minutes * 60) }

    private func device(_ id: String, first: Double = 0, last: Double) -> Device {
        Device(id: id, firstSeen: at(first), lastSeen: at(last))
    }

    /// Looks once a minute, the way the app does, with what the scan sees at that minute.
    private func look(_ keeper: inout PresenceKeeper, from: Double, to: Double, _ seen: (Double) -> [Device]) {
        var minute = from
        while minute <= to {
            keeper.take(seen(minute), looking: true, at: at(minute), calendar: Self.utc)
            minute += 1
        }
    }

    private func kinds(_ keeper: PresenceKeeper, _ id: String) -> [PresenceLog.Event.Kind] {
        keeper.log.events(for: id).map(\.kind)
    }

    @Test func aFirstSightingGoesDownOnce() {
        var keeper = PresenceKeeper()
        let worthSaving = keeper.take([device("tv", last: 0)], looking: true, at: at(0), calendar: Self.utc)
        #expect(worthSaving)
        keeper.take([device("tv", last: 1)], looking: true, at: at(1), calendar: Self.utc)
        #expect(keeper.log.events(for: "tv") == [PresenceLog.Event(device: "tv", kind: .first, at: at(0), since: nil)])
    }

    @Test func aDeviceTheAppAlreadyRememberedIsFirstSeenWhenItReallyWas() {
        var keeper = PresenceKeeper()
        keeper.take([device("tv", first: -30 * 1440, last: 0)], looking: true, at: at(0), calendar: Self.utc)
        #expect(keeper.log.events(for: "tv").first?.at == at(-30 * 1440))
    }

    @Test func halfAnHourOfSilenceWhileLookingIsALeaving() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 39) { [self.device("tv", last: min($0, 10))] }
        #expect(kinds(keeper, "tv") == [.first])
        keeper.take([device("tv", last: 10)], looking: true, at: at(40), calendar: Self.utc)
        // It left when it was last heard from, not when the app noticed.
        #expect(keeper.log.events(for: "tv").first == PresenceLog.Event(device: "tv", kind: .left, at: at(10), since: nil))
        look(&keeper, from: 41, to: 90) { _ in [self.device("tv", last: 10)] }
        #expect(kinds(keeper, "tv") == [.left, .first])
    }

    @Test func aDeviceHeardFromAgainIsBackAndSaysHowLongItWasGone() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 60) { [self.device("tv", last: min($0, 10))] }
        keeper.take([device("tv", last: 200)], looking: true, at: at(200), calendar: Self.utc)
        #expect(keeper.log.events(for: "tv").first == PresenceLog.Event(device: "tv", kind: .back, at: at(200), since: at(10)))
        look(&keeper, from: 201, to: 215) { [self.device("tv", last: $0)] }
        #expect(kinds(keeper, "tv") == [.back, .left, .first])
    }

    @Test func aShortSilenceIsNotALeaving() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 80) { [self.device("phone", last: $0 < 10 ? $0 : $0 < 35 ? 10 : $0)] }
        #expect(kinds(keeper, "phone") == [.first])
    }

    @Test func nothingLeavesWhileTheAppWasNotLooking() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 12) { [self.device("tv", last: min($0, 10))] }
        // The Mac slept for hours. On waking, the app has not looked long enough to say anything left.
        look(&keeper, from: 300, to: 329) { _ in [self.device("tv", last: 10)] }
        #expect(kinds(keeper, "tv") == [.first])
        keeper.take([device("tv", last: 10)], looking: true, at: at(330), calendar: Self.utc)
        #expect(kinds(keeper, "tv") == [.left, .first])
        #expect(keeper.log.events(for: "tv").first?.at == at(10))
    }

    @Test func aShortPauseInLookingDoesNotStartTheWaitAgain() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 10) { [self.device("tv", last: $0)] }
        // A long pass of a big network: four minutes with no look.
        look(&keeper, from: 14, to: 41) { _ in [self.device("tv", last: 10)] }
        #expect(kinds(keeper, "tv") == [.left, .first])
    }

    @Test func beforeAWholePassSightingsCountButNothingLeaves() {
        var keeper = PresenceKeeper()
        // The app has just opened: it remembers the tv from last night and is hearing the lamp now.
        var minute = 0.0
        while minute <= 45 {
            keeper.take(
                [device("tv", first: -600, last: -500), device("lamp", last: minute)], looking: false, at: at(minute), calendar: Self.utc)
            minute += 1
        }
        #expect(kinds(keeper, "tv") == [.first])
        #expect(kinds(keeper, "lamp") == [.first])
        #expect(keeper.log.attendance(for: "lamp", days: 2, until: at(45), calendar: Self.utc) == [.unwatched, .here])
        // The tv was heard yesterday, when the app was open, and not yet today.
        #expect(keeper.log.attendance(for: "tv", days: 2, until: at(45), calendar: Self.utc) == [.here, .away])
        // Once whole passes begin, the half hour of silence is counted from then.
        look(&keeper, from: 46, to: 75) { [self.device("tv", first: -600, last: -500), self.device("lamp", last: $0)] }
        #expect(kinds(keeper, "tv") == [.first])
        keeper.take([device("tv", first: -600, last: -500), device("lamp", last: 76)], looking: true, at: at(76), calendar: Self.utc)
        #expect(kinds(keeper, "tv") == [.left, .first])
    }

    @Test func aDeviceThatDroppedOutOfTheListStillLeaves() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 5) { [self.device("guest", last: $0)] }
        look(&keeper, from: 6, to: 40) { _ in [] }
        #expect(keeper.log.events(for: "guest").first == PresenceLog.Event(device: "guest", kind: .left, at: at(5), since: nil))
    }

    @Test func daysHereAwayAndNotWatchedAreToldApart() {
        var keeper = PresenceKeeper()
        // Day 0: both here. Day 1: the app was not open. Day 2: only the lamp.
        keeper.take([device("tv", last: 0), device("lamp", last: 0)], looking: true, at: at(0), calendar: Self.utc)
        keeper.take([device("tv", last: 0), device("lamp", last: 2 * 1440)], looking: true, at: at(2 * 1440), calendar: Self.utc)
        let tv = keeper.log.attendance(for: "tv", days: 4, until: at(2 * 1440), calendar: Self.utc)
        #expect(tv == [.unwatched, .here, .unwatched, .away])
        #expect(keeper.log.attendance(for: "lamp", days: 3, until: at(2 * 1440), calendar: Self.utc) == [.here, .unwatched, .here])
    }

    @Test func aDeviceThatGetsANewIdentityKeepsItsHistory() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 45) { [self.device("ip:192.168.1.20", last: min($0, 10))] }
        keeper.rekey(["ip:192.168.1.20": "name:tv"])
        #expect(keeper.log.events(for: "ip:192.168.1.20").isEmpty)
        #expect(kinds(keeper, "name:tv") == [.left, .first])
        #expect(keeper.log.attendance(for: "name:tv", days: 1, until: at(45), calendar: Self.utc) == [.here])
        // The old identity does not leave a second time.
        look(&keeper, from: 46, to: 90) { _ in [self.device("name:tv", last: 10)] }
        #expect(keeper.log.events.count == 2)
    }

    @Test func forgettingADeviceForgetsItsHistory() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 45) { [self.device("tv", last: min($0, 10)), self.device("lamp", last: $0)] }
        keeper.forget("tv")
        #expect(keeper.log.events(for: "tv").isEmpty)
        #expect(keeper.log.attendance(for: "tv", days: 1, until: at(45), calendar: Self.utc) == [.away])
        look(&keeper, from: 46, to: 90) { [self.device("lamp", last: $0)] }
        #expect(keeper.log.events.map(\.device) == ["lamp"])
    }

    @Test func returnsAfterALongAbsenceCanBeAskedFor() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 45) { [self.device("guest", last: min($0, 5)), self.device("phone", last: min($0, 5))] }
        // Three days on, the guest is back. The phone came back after an hour.
        let later = 3.0 * 1440
        look(&keeper, from: 100, to: 101) { [self.device("guest", last: 5), self.device("phone", last: $0)] }
        look(&keeper, from: later, to: later + 1) { [self.device("guest", last: $0), self.device("phone", last: $0)] }
        let back = keeper.log.returns(since: at(later - 60), awayAtLeast: 86_400)
        #expect(back.keys.sorted() == ["guest"])
        #expect(abs((back["guest"] ?? 0) - (later - 5) * 60) < 1)
    }

    @Test func oldComingsAndGoingsAreDroppedButTheFirstSightingStays() {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 45) { [self.device("tv", last: min($0, 10))] }
        // Most of a year later the app looks again.
        let later = 300.0 * 1440
        look(&keeper, from: later, to: later + 1) { [self.device("tv", last: $0)] }
        #expect(kinds(keeper, "tv") == [.back, .first])
        #expect(keeper.log.attendance(for: "tv", days: 1, until: at(later), calendar: Self.utc) == [.here])
    }

    @Test func theLogSurvivesBeingSavedAndRead() async throws {
        var keeper = PresenceKeeper()
        look(&keeper, from: 0, to: 45) { [self.device("tv", last: min($0, 10))] }
        let folder = FileManager.default.temporaryDirectory.appending(path: "netmap-history-\(UUID().uuidString)")
        let network = NetworkID(value: "upnp:uuid:router-1", isStrong: true)
        let store = HistoryStore(folder: folder)
        await store.save(keeper.log, network: network)
        #expect(await store.load(network: network) == keeper.log)
        #expect(await store.load(network: NetworkID(value: "upnp:uuid:router-2", isStrong: true)) == PresenceLog())
        // It is kept apart from the list of devices, which other code reads by file type.
        let beside = try FileManager.default.contentsOfDirectory(at: folder.appending(path: "history"), includingPropertiesForKeys: nil)
        #expect(beside.count == 1)
        // A keeper started from the saved log carries on where it left off.
        var next = PresenceKeeper(log: await store.load(network: network))
        next.take([device("tv", last: 500)], looking: true, at: at(500), calendar: Self.utc)
        #expect(next.log.events(for: "tv").first?.kind == .back)
    }
}

@Suite struct DeviceHistoryTests {
    private let calendar = PresenceTests.utc
    private let locale = Locale(identifier: "en_US")
    private func at(_ minutes: Double) -> Date { PresenceTests.start.addingTimeInterval(minutes * 60) }

    private func keeper(_ id: String) -> PresenceKeeper {
        var keeper = PresenceKeeper()
        // First seen ten days ago, went quiet three days ago, back today.
        let first = -10.0 * 1440, left = -3.0 * 1440
        keeper.take([Device(id: id, firstSeen: at(first), lastSeen: at(left))], looking: true, at: at(left), calendar: calendar)
        var minute = left + 1
        while minute <= left + 31 {
            keeper.take([Device(id: id, firstSeen: at(first), lastSeen: at(left))], looking: true, at: at(minute), calendar: calendar)
            minute += 1
        }
        keeper.take([Device(id: id, firstSeen: at(first), lastSeen: at(0))], looking: true, at: at(0), calendar: calendar)
        return keeper
    }

    @Test func theLatestComingsAndGoingsAreSaidInPlainWords() {
        let device = Device(id: "name:tv", firstSeen: at(-10 * 1440), lastSeen: at(0))
        let history = DeviceHistory(for: device, in: keeper("name:tv").log, at: at(5), calendar: calendar, locale: locale)
        #expect(history.lines.map(\.what) == ["Came back after 3 days away", "Went quiet", "First seen"])
        #expect(history.lines.map(\.kind) == [.back, .left, .first])
        #expect(history.lines[0].when.hasPrefix("Today"))
        #expect(history.lines[0].when.contains("8:00"))
        #expect(history.lines[1].when.hasPrefix("Jan 12"))
        #expect(history.lines[2].when.hasPrefix("Jan 5"))
        #expect(history.caveat == nil)
    }

    @Test func theLastTwoWeeksAreMarkedDayByDay() {
        let device = Device(id: "name:tv", firstSeen: at(-10 * 1440), lastSeen: at(0))
        let history = DeviceHistory(for: device, in: keeper("name:tv").log, at: at(5), calendar: calendar, locale: locale)
        #expect(history.days.count == 14)
        #expect(history.days.last?.state == .here && history.days.last?.isToday == true)
        #expect(history.days.last?.label == "Fri, Jan 15: here")
        // Three days ago it was here, then went quiet; the days between were not watched.
        #expect(history.days[10].state == .here)
        #expect(history.days[11].state == .unwatched && history.days[11].label == "Wed, Jan 13: Roll Call was not open")
        // Ten days ago it was first seen, before the app kept a history.
        #expect(history.days[3].state == .here)
        #expect(history.days[0].state == .unwatched)
        #expect(history.hasUnwatchedDays)
    }

    @Test func aDeviceKnownOnlyByItsAddressSaysSo() {
        let device = Device(id: "ip:192.168.1.20", firstSeen: at(-10 * 1440), lastSeen: at(0))
        let history = DeviceHistory(for: device, in: keeper("ip:192.168.1.20").log, at: at(5), calendar: calendar, locale: locale)
        #expect(history.caveat == "The app knows this device only by its address, so this is the history of whatever held that address.")
    }

    @Test func aDeviceWithNoHistoryYetSaysNothing() {
        let device = Device(id: "name:tv", firstSeen: at(0), lastSeen: at(0))
        let history = DeviceHistory(for: device, in: PresenceLog(), at: at(5), calendar: calendar, locale: locale)
        #expect(history.lines.isEmpty && history.isEmpty)
    }

    @Test func yesterdayIsCalledYesterdayAndOtherYearsNameTheYear() {
        var keeper = PresenceKeeper()
        keeper.take([Device(id: "tv", firstSeen: at(-400 * 1440), lastSeen: at(-1440))], looking: true, at: at(-1440), calendar: calendar)
        var minute = -1440.0 + 1
        while minute <= -1440 + 31 {
            keeper.take([Device(id: "tv", firstSeen: at(-400 * 1440), lastSeen: at(-1440))], looking: true, at: at(minute), calendar: calendar)
            minute += 1
        }
        let history = DeviceHistory(
            for: Device(id: "tv", firstSeen: at(-400 * 1440), lastSeen: at(-1440)), in: keeper.log, at: at(0), calendar: calendar,
            locale: locale)
        #expect(history.lines.map(\.what) == ["Went quiet", "First seen"])
        #expect(history.lines[0].when.hasPrefix("Yesterday"))
        #expect(history.lines[1].when.contains("2025"))
    }
}
