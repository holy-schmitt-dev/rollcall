import Testing
@testable import NetworkMapCore

/// The divider between the desk and the list under it.
@Suite struct SplitLayoutTests {
    @Test func theDeskTakesTheShareTheUserChose() {
        #expect(SplitLayout.deskHeight(room: 1000, share: 0.6) == 600)
        #expect(SplitLayout.deskHeight(room: 1400, share: SplitLayout.usualShare) == 1400 * SplitLayout.usualShare)
    }

    @Test func neitherTheDeskNorTheListCanBeSqueezedAway() {
        #expect(SplitLayout.deskHeight(room: 1000, share: 0.05) == SplitLayout.leastDesk)
        #expect(SplitLayout.deskHeight(room: 1000, share: 0.99) == 1000 - SplitLayout.leastList)
        #expect(SplitLayout.deskHeight(room: 1000, share: -3) == SplitLayout.leastDesk)
    }

    @Test func aShortWindowSharesWhatLittleThereIs() {
        let desk = SplitLayout.deskHeight(room: 250, share: 0.6)
        #expect(desk == 130 && 250 - desk == SplitLayout.leastList)
        #expect(SplitLayout.deskHeight(room: 100, share: 0.6) == 50)
        #expect(SplitLayout.deskHeight(room: 0, share: 0.6) == 0)
        #expect(SplitLayout.deskHeight(room: -40, share: 0.6) == 0)
    }

    @Test func draggingTheDividerSetsTheShareWithinTheSameLimits() {
        #expect(SplitLayout.share(forDesk: 300, room: 1000) == 0.3)
        #expect(SplitLayout.share(forDesk: 20, room: 1000) == SplitLayout.leastDesk / 1000)
        #expect(SplitLayout.share(forDesk: 5000, room: 1000) == (1000 - SplitLayout.leastList) / 1000)
        #expect(SplitLayout.share(forDesk: 300, room: 0) == SplitLayout.usualShare)
        // What a drag sets is what the desk then gets.
        let share = SplitLayout.share(forDesk: 412, room: 900)
        #expect(SplitLayout.deskHeight(room: 900, share: share) == 412)
    }
}
