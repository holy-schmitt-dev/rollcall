import Foundation
import Testing
@testable import NetworkMapCore

@Suite struct HardwareAddressTests {
    @Test func padsShortOctetsAndLowercases() {
        #expect(HardwareAddress("d0:3f:27:1:a:ff")?.description == "d0:3f:27:01:0a:ff")
    }

    @Test func dashesAndCapitalsAreTheSameAddress() {
        #expect(HardwareAddress("D0-3F-27-01-0A-FF") == HardwareAddress("d0:3f:27:1:a:ff"))
    }

    @Test func rejectsTextThatIsNotAnAddress() {
        #expect(HardwareAddress("(incomplete)") == nil)
        #expect(HardwareAddress("d0:3f:27:01:0a") == nil)
        #expect(HardwareAddress("d0:3f:27:01:0a:zz") == nil)
    }

    @Test func prefixIsTheMakerPart() {
        #expect(HardwareAddress("d0:3f:27:01:0a:ff")?.prefix == "d0:3f:27")
    }

    @Test func privateAddressesAreRecognised() throws {
        #expect(try #require(HardwareAddress("f2:11:22:33:44:55")).isPrivate)
        #expect(try !#require(HardwareAddress("d0:3f:27:01:0a:ff")).isPrivate)
    }
}

@Suite struct IPv4Tests {
    @Test func roundTripsText() {
        #expect(IPv4("192.168.1.216")?.description == "192.168.1.216")
    }

    @Test func rejectsOutOfRangeAndMalformed() {
        #expect(IPv4("192.168.1.300") == nil)
        #expect(IPv4("192.168.1") == nil)
        #expect(IPv4("192.168.1.x") == nil)
    }

    @Test func sortsNumericallyNotAsText() throws {
        #expect(try #require(IPv4("192.168.1.20")) < #require(IPv4("192.168.1.100")))
    }
}

@Suite struct DeviceTests {
    private func device(
        maker: String? = nil, kind: DeviceKind = .unknown, deviceName: String? = nil, model: String? = nil,
        userName: String? = nil, userKind: DeviceKind? = nil, evidence: [Evidence] = []
    ) -> Device {
        Device(
            id: "d0:3f:27:01:0a:ff", hardwareAddress: HardwareAddress("d0:3f:27:01:0a:ff"),
            addresses: [IPv4("192.168.1.20")!], evidence: evidence, maker: maker, kind: kind, kindIsGuess: false,
            deviceName: deviceName, model: model, userName: userName, userKind: userKind,
            firstSeen: Date(timeIntervalSince1970: 1_000), lastSeen: Date(timeIntervalSince1970: 2_000),
            lastReplyMs: 71.08, openPorts: [80])
    }

    @Test func theUsersNameWins() {
        #expect(device(maker: "Wyze", deviceName: "wyzecam", userName: "Porch camera").displayName == "Porch camera")
    }

    @Test func thenTheNameTheDeviceGives() {
        #expect(device(maker: "Wyze", deviceName: "wyzecam").displayName == "wyzecam")
    }

    @Test func thenTheMaker() {
        #expect(device(maker: "Wyze").displayName == "Unnamed Wyze device")
    }

    @Test func otherwiseUnknown() {
        #expect(device().displayName == "Unknown device")
    }

    @Test func theUsersKindOutranksTheRules() {
        #expect(device(kind: .unknown, userKind: .bulb).effectiveKind == .bulb)
        #expect(device(kind: .camera).effectiveKind == .camera)
    }

    @Test func saysModelAndSoftwareWhenAVersionIsKnown() {
        let version = Evidence(source: .bonjour, key: "text.osvers", value: "27.2.1")
        #expect(device(maker: "Apple", model: "Apple TV 4K", evidence: [version]).says == .modelAndSoftware)
    }

    @Test func saysMakerAndModel() {
        #expect(device(maker: "Sony", model: "K-65XR80").says == .makerAndModel)
    }

    @Test func saysANameWhenThatIsAll() {
        #expect(device(deviceName: "connector_9fb7").says == .name)
    }

    @Test func saysItsTypeWhenOnlyTheKindIsKnown() {
        #expect(device(kind: .phone).says == .type)
    }

    @Test func saysNothing() {
        #expect(device().says == .nothing)
    }

    @Test func survivesAJSONRoundTrip() throws {
        let original = device(maker: "Sony", kind: .television, deviceName: "Family room", model: "K-65XR80",
                              userName: "TV", userKind: .television,
                              evidence: [Evidence(source: .upnp, key: "modelName", value: "K-65XR80")])
        let decoded = try JSONDecoder().decode(Device.self, from: JSONEncoder().encode(original))
        #expect(decoded == original)
    }
}
