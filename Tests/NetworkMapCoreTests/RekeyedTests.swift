import Foundation
import Testing
@testable import NetworkMapCore

@Suite struct RekeyedTests {
    private let then = Date(timeIntervalSince1970: 0)

    private func device(_ id: String, _ last: String...) -> Device {
        Device(id: id, addresses: last.map { ip($0) }, firstSeen: then, lastSeen: then)
    }

    @Test func aDeviceKnownByANewIDIsMatchedByItsAddress() {
        let before = [device("ip:192.168.1.77", ".77"), device("host:tv.local", ".40")]
        let after = [device("host:kitchen.local", ".77"), device("host:tv.local", ".40")]
        #expect(Rekeyed.ids(from: before, to: after) == ["ip:192.168.1.77": "host:kitchen.local"])
    }

    @Test func aDeviceThatLeftAndOneThatArrivedAreNotTheSameDevice() {
        let before = [device("ip:192.168.1.77", ".77")]
        let after = [device("host:kitchen.local", ".78")]
        #expect(Rekeyed.ids(from: before, to: after).isEmpty)
    }

    @Test func aDeviceThatKeptItsIDIsNeverMatchedToAnother() {
        // .40 went from the television to a newcomer; the television is still known by its own id.
        let before = [device("host:tv.local", ".40")]
        let after = [device("host:tv.local", ".41"), device("host:new.local", ".40")]
        #expect(Rekeyed.ids(from: before, to: after).isEmpty)
    }

    @Test func twoDevicesThatTurnOutToBeOneBothLeadToIt() {
        let before = [device("ip:192.168.1.77", ".77"), device("ip:192.168.1.78", ".78")]
        let after = [device("host:nas.local", ".77", ".78")]
        #expect(Rekeyed.ids(from: before, to: after) == ["ip:192.168.1.77": "host:nas.local", "ip:192.168.1.78": "host:nas.local"])
    }

    @Test func nothingIsRekeyedWhenNothingChanged() {
        let devices = [device("host:tv.local", ".40"), device("ip:192.168.1.77", ".77")]
        #expect(Rekeyed.ids(from: devices, to: devices).isEmpty)
    }
}
