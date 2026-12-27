import Foundation
import Testing
@testable import NetworkMapCore

@Suite struct NewArrivalsTests {
    private func device(_ id: String, seen: TimeInterval) -> Device {
        Device(id: id, firstSeen: Date(timeIntervalSince1970: seen), lastSeen: Date(timeIntervalSince1970: seen))
    }

    private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

    @Test func nothingIsNewOnANetworkThatHasNeverBeenLookedOver() {
        #expect(!NewArrivals().isNew(device("a", seen: 50)))
    }

    @Test func aDeviceFirstSeenAfterTheNetworkWasHeardOutIsNew() {
        var arrivals = NewArrivals()
        arrivals.settle(.listen, at: at(100))
        #expect(!arrivals.isNew(device("old", seen: 50)))
        #expect(!arrivals.isNew(device("same moment", seen: 100)))
        #expect(arrivals.isNew(device("late", seen: 150)))
    }

    @Test func aNetworkIsOnlyLookedOverForTheFirstTimeOnce() {
        var arrivals = NewArrivals()
        arrivals.settle(.listen, at: at(100))
        arrivals.settle(.listen, at: at(500))
        #expect(arrivals.isNew(device("late", seen: 150)))
    }

    @Test func theFirstCloseLookIsNotAFloodOfArrivals() {
        var arrivals = NewArrivals()
        arrivals.settle(.listen, at: at(100))
        arrivals.settle(.lookClosely, at: at(200))
        // The quiet devices a first close look turns up were there all along.
        #expect(!arrivals.isNew(device("quiet", seen: 150)))
        #expect(arrivals.isNew(device("joined later", seen: 250)))
    }

    @Test func nothingIsNewWhileTheFirstCloseLookIsStillRunning() {
        var arrivals = NewArrivals()
        arrivals.settle(.listen, at: at(100))
        let quiet = device("quiet", seen: 150)
        // The sweep found it and has not finished: it was there all along.
        #expect(!arrivals.isNew(quiet, during: .lookClosely))
        // While only listening, a device first heard after the network was heard out is news.
        #expect(arrivals.isNew(quiet, during: .listen))
        arrivals.settle(.lookClosely, at: at(200))
        #expect(!arrivals.isNew(quiet, during: .lookClosely))
        #expect(arrivals.isNew(device("joined later", seen: 250), during: .lookClosely))
    }

    @Test func aPickFollowsADeviceThatIsNowKnownByAnotherID() {
        var arrivals = NewArrivals()
        arrivals.settle(.listen, at: at(100))
        arrivals.pick(device("ip:192.168.1.77", seen: 150))
        arrivals.follow(["ip:192.168.1.77": "host:kitchen.local"])
        #expect(!arrivals.isNew(device("host:kitchen.local", seen: 150)))
        // One that nobody picked is still news under its new id.
        arrivals.follow(["ip:192.168.1.78": "host:hall.local"])
        #expect(arrivals.isNew(device("host:hall.local", seen: 150)))
    }

    @Test func pickingADeviceTakesItOffTheNewTray() {
        var arrivals = NewArrivals()
        arrivals.settle(.listen, at: at(100))
        arrivals.pick(device("late", seen: 150))
        #expect(!arrivals.isNew(device("late", seen: 150)))
        #expect(arrivals.isNew(device("other", seen: 160)))
    }

    @Test func pickingADeviceThatIsNotNewRemembersNothing() {
        var arrivals = NewArrivals()
        arrivals.settle(.listen, at: at(100))
        arrivals.pick(device("old", seen: 50))
        #expect(arrivals.picked.isEmpty)
    }

    @Test func picksOfDevicesThatAreGoneAreDropped() {
        var arrivals = NewArrivals()
        arrivals.settle(.listen, at: at(100))
        arrivals.pick(device("late", seen: 150))
        arrivals.pick(device("gone", seen: 160))
        arrivals.prune(to: ["late", "someone else"])
        #expect(arrivals.picked == ["late"])
    }

    @Test func itComesBackTheSameAfterBeingSaved() throws {
        var arrivals = NewArrivals()
        arrivals.settle(.listen, at: at(100))
        arrivals.settle(.lookClosely, at: at(200))
        arrivals.pick(device("late", seen: 250))
        let read = try JSONDecoder().decode(NewArrivals.self, from: JSONEncoder().encode(arrivals))
        #expect(read == arrivals)
    }
}
