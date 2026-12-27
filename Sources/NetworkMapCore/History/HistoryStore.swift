import Foundation

/// Keeps each network's history between launches: one JSON file per network, on this Mac only.
public actor HistoryStore {
    public static let standard = HistoryStore(folder: URL.applicationSupportDirectory.appending(path: "NetworkMap"))

    private let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// An empty log when there is no file or it cannot be read.
    public func load(network: NetworkID) -> PresenceLog {
        read(network) ?? PresenceLog()
    }

    public func save(_ log: PresenceLog, network: NetworkID) {
        let path = file(network)
        let manager = FileManager.default
        try? manager.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        if manager.fileExists(atPath: path.path(percentEncoded: false)), read(network) == nil {
            // Keep a file that could not be read; the user may want it back.
            let aside = path.deletingPathExtension().appendingPathExtension("\(Int(Date().timeIntervalSince1970)).corrupt")
            try? manager.moveItem(at: path, to: aside)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(log) else { return }
        try? data.write(to: path, options: [.atomic])
        try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path(percentEncoded: false))
    }

    private func file(_ network: NetworkID) -> URL {
        folder.appending(path: "history").appending(path: network.fileStem + ".json")
    }

    private func read(_ network: NetworkID) -> PresenceLog? {
        guard let data = try? Data(contentsOf: file(network)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(PresenceLog.self, from: data)
    }
}
