import Foundation
import Testing
@testable import NetworkMapCore

@Suite struct StoreTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 86_400
    let folder = FileManager.default.temporaryDirectory.appending(path: "netmap-store-\(UUID().uuidString)")
    let network = NetworkID(value: "upnp:uuid:router-1", isStrong: true)

    private func store() -> InventoryStore { InventoryStore(folder: folder, now: { Self.now }) }

    /// The app's own folder is "Application Support": a space in the path must not stop a file being kept private.
    @Test func savedFilesArePrivateEvenUnderAFolderWithASpaceInItsName() async throws {
        let spaced = FileManager.default.temporaryDirectory.appending(path: "netmap store \(UUID().uuidString)")
        let manager = FileManager.default
        await InventoryStore(folder: spaced, now: { Self.now }).save([device("a")], network: network)
        var log = PresenceKeeper()
        log.take([device("a")], looking: false, at: Self.now)
        await HistoryStore(folder: spaced).save(log.log, network: network)
        for part in ["networks", "history"] {
            let file = try #require(try manager.contentsOfDirectory(at: spaced.appending(path: part), includingPropertiesForKeys: nil).first)
            let mode = try manager.attributesOfItem(atPath: file.path(percentEncoded: false))[.posixPermissions] as? Int
            #expect(mode == 0o600, "\(part)")
        }
    }

    private func device(_ id: String, seenDaysAgo days: Double = 0, hardware: String? = nil, name: String? = nil) -> Device {
        Device(
            id: id, hardwareAddress: hardware.flatMap { HardwareAddress($0) }, addresses: [ip(".20")],
            evidence: [Evidence(source: .routerName, key: "name", value: "porch-cam.lan")], maker: "Wyze", kind: .camera,
            kindIsGuess: true, deviceName: "porch cam", userName: name, firstSeen: Self.now - 30 * Self.day,
            lastSeen: Self.now - days * Self.day, lastReplyMs: 71.08, openPorts: [80])
    }

    private var file: URL {
        get throws {
            let files = try FileManager.default.contentsOfDirectory(at: folder.appending(path: "networks"), includingPropertiesForKeys: nil)
            return try #require(files.first { $0.pathExtension == "json" })
        }
    }

    @Test func whatIsSavedIsWhatIsLoaded() async throws {
        let devices = [device("host:cam.local"), device("d0:3f:27:00:00:01", hardware: "d0:3f:27:00:00:01", name: "Porch")]
        await store().save(devices, network: network)
        #expect(await store().load(network: network) == devices)
        #expect(await store().load(network: NetworkID(value: "upnp:uuid:other", isStrong: true)).isEmpty)
        #expect(try file.lastPathComponent.count == 16 + ".json".count)
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func aRenameSurvivesALaterSaveOfFreshlyScannedDevices() async {
        let store = store()
        await store.save([device("host:cam.local")], network: network)
        await store.rename("host:cam.local", to: "Porch", kind: .doorbell, maker: "Reolink", network: network)
        await store.save([device("host:cam.local"), device("host:new.local")], network: network)
        let loaded = await self.store().load(network: network)
        #expect(loaded.first { $0.id == "host:cam.local" }?.userName == "Porch")
        #expect(loaded.first { $0.id == "host:cam.local" }?.userKind == .doorbell)
        #expect(loaded.first { $0.id == "host:cam.local" }?.userMaker == "Reolink")
        #expect(loaded.count == 2)
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func aDeviceLeavesTheDeskAfterFourteenDaysUnseen() {
        #expect(device("host:a.local", seenDaysAgo: 13).onDesk(at: Self.now))
        #expect(!device("host:a.local", seenDaysAgo: 15).onDesk(at: Self.now))
    }

    @Test func throwawayDevicesAreForgottenAfterFourteenDaysAndRealOnesAreKept() async {
        var branded = device("ip:192.168.1.23", seenDaysAgo: 15)
        branded.userMaker = "Reolink"
        var sorted = device("ip:192.168.1.24", seenDaysAgo: 15)
        sorted.userKind = .camera
        let devices = [
            device("5e:06:1f:00:00:09", seenDaysAgo: 15, hardware: "5e:06:1f:00:00:09"),  // a private, randomised address
            device("d0:3f:27:00:00:01", seenDaysAgo: 15, hardware: "d0:3f:27:00:00:01"),  // a maker's address
            device("ip:192.168.1.20", seenDaysAgo: 15),
            device("ip:192.168.1.21", seenDaysAgo: 15, name: "Attic sensor"),
            device("ip:192.168.1.22", seenDaysAgo: 13),
            device("host:cam.local", seenDaysAgo: 15),
            branded,
            sorted,
        ]
        await store().save(devices, network: network)
        let kept = await store().load(network: network).map(\.id)
        // Anything the owner described is kept, whether by a name, a brand or a kind.
        #expect(kept == ["d0:3f:27:00:00:01", "ip:192.168.1.21", "ip:192.168.1.22", "host:cam.local", "ip:192.168.1.23", "ip:192.168.1.24"])
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func forgettingRemovesOneDevice() async {
        let store = store()
        await store.save([device("host:a.local"), device("host:b.local")], network: network)
        await store.forget("host:a.local", network: network)
        #expect(await store.load(network: network).map(\.id) == ["host:b.local"])
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func aCorruptFileLoadsAsEmptyAndIsKept() async throws {
        await store().save([device("host:a.local")], network: network)
        let path = try file
        try Data("{ not json".utf8).write(to: path)
        #expect(await store().load(network: network).isEmpty)
        #expect(try Data(contentsOf: path) == Data("{ not json".utf8))

        await store().save([device("host:b.local")], network: network)
        #expect(await store().load(network: network).map(\.id) == ["host:b.local"])
        let aside = try FileManager.default.contentsOfDirectory(at: folder.appending(path: "networks"), includingPropertiesForKeys: nil)
        #expect(aside.contains { $0.lastPathComponent.hasSuffix(".corrupt") })
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func aMissingFolderIsJustAnEmptyInventory() async {
        #expect(await store().load(network: network).isEmpty)
    }
}
