import Foundation

extension Device {
    /// How long a device stays on the desk after it was last seen.
    public static let deskStay: TimeInterval = 14 * 86_400

    /// A device that has not been seen for 14 days leaves the desk. It is still remembered.
    public func onDesk(at now: Date) -> Bool { now.timeIntervalSince(lastSeen) <= Self.deskStay }

    /// Randomised and address-only entries that are gone for good are not worth remembering.
    fileprivate func isWorthKeeping(at now: Date) -> Bool {
        if onDesk(at: now) { return true }
        if let hardwareAddress { return !hardwareAddress.isPrivate }
        // Anything the owner described is kept, whether by a name, a brand or a kind.
        let described = !(userName ?? "").isEmpty || !(userMaker ?? "").isEmpty || userKind != nil
        return !id.hasPrefix("ip:") || described
    }
}

/// Remembers each network's devices between launches: one JSON file per network, on this Mac only.
public actor InventoryStore: InventoryStoring {
    public static let standard = InventoryStore(
        folder: URL.applicationSupportDirectory.appending(path: "NetworkMap"))

    private struct Saved: Codable {
        var version = 1
        var devices: [Device]
    }

    private let folder: URL
    private let now: @Sendable () -> Date

    public init(folder: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.folder = folder
        self.now = now
    }

    public func load(network: NetworkID) -> [Device] {
        let time = now()
        return (read(network) ?? []).filter { $0.isWorthKeeping(at: time) }
    }

    /// Saves the scanned devices. What the user called a device is kept even when the scan knows nothing of it.
    public func save(_ devices: [Device], network: NetworkID) {
        var named: [String: Device] = [:]
        for device in read(network) ?? [] { named[device.id] = device }
        write(devices.map { device in
            var device = device
            device.userName = device.userName ?? named[device.id]?.userName
            device.userKind = device.userKind ?? named[device.id]?.userKind
            device.userMaker = device.userMaker ?? named[device.id]?.userMaker
            return device
        }, network)
    }

    public func rename(_ id: String, to name: String?, kind: DeviceKind?, maker: String?, network: NetworkID) {
        guard var devices = read(network), let index = devices.firstIndex(where: { $0.id == id }) else { return }
        devices[index].userName = name
        devices[index].userKind = kind
        devices[index].userMaker = maker
        write(devices, network)
    }

    public func forget(_ id: String, network: NetworkID) {
        guard var devices = read(network) else { return }
        devices.removeAll { $0.id == id }
        write(devices, network)
    }

    private func file(_ network: NetworkID) -> URL {
        folder.appending(path: "networks").appending(path: network.fileStem + ".json")
    }

    /// Nil when there is no file or it cannot be read.
    private func read(_ network: NetworkID) -> [Device]? {
        guard let data = try? Data(contentsOf: file(network)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode(Saved.self, from: data))?.devices
    }

    private func write(_ devices: [Device], _ network: NetworkID) {
        let path = file(network)
        let manager = FileManager.default
        try? manager.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        if manager.fileExists(atPath: path.path(percentEncoded: false)), read(network) == nil {
            // Keep a file that could not be read; the user may want it back.
            let aside = path.deletingPathExtension().appendingPathExtension("\(Int(now().timeIntervalSince1970)).corrupt")
            try? manager.moveItem(at: path, to: aside)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(Saved(devices: devices)) else { return }
        try? data.write(to: path, options: [.atomic])
        try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path(percentEncoded: false))
    }
}
