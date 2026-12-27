import Foundation

/// Descriptions already written, by writer and by brief, so nothing is asked twice for the same evidence.
/// Only what is kept with `onDisk` reaches the file. That includes an answer the check turned away:
/// the same question would get the same answer, so it is not asked again at the next launch.
public actor TellingCache {
    public enum Remembered: Sendable, Equatable {
        case never
        case refused
        case kept(Telling)
    }

    /// The app's own cache: one file on this Mac, beside the remembered devices.
    public static let standard = TellingCache(
        file: URL.applicationSupportDirectory.appending(path: "NetworkMap").appending(path: "words.json"))

    private struct Entry: Codable {
        let key: String
        /// nil for an answer that was turned away.
        let telling: Telling?
    }

    private let file: URL?
    private let most: Int
    private var kept: [String: Telling]
    /// What the file holds, oldest first.
    private var saved: [Entry]
    private var refused: Set<String> = []

    /// `file` nil keeps everything in memory only. The file holds at most `most` answers, the newest.
    public init(file: URL?, most: Int = 2000) {
        self.file = file
        self.most = most
        var entries: [Entry] = []
        if let file, let data = try? Data(contentsOf: file), let read = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = Array(read.suffix(most))
        }
        saved = entries
        var latest: [String: Telling?] = [:]
        for entry in entries { latest[entry.key] = entry.telling }
        kept = latest.compactMapValues { $0 }
        refused = Set(latest.filter { $0.value == nil }.keys)
    }

    public func telling(writer: String, fingerprint: String) -> Remembered {
        let key = Self.key(writer, fingerprint)
        if let telling = kept[key] { return .kept(telling) }
        return refused.contains(key) ? .refused : .never
    }

    /// Remembers an answer, or with nil that there was none worth showing.
    public func keep(_ telling: Telling?, writer: String, fingerprint: String, onDisk: Bool) {
        let key = Self.key(writer, fingerprint)
        if let telling {
            refused.remove(key)
            kept[key] = telling
        } else {
            kept[key] = nil
            refused.insert(key)
        }
        guard onDisk, let file else { return }
        saved.removeAll { $0.key == key }
        saved.append(Entry(key: key, telling: telling))
        if saved.count > most { saved.removeFirst(saved.count - most) }
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    private static func key(_ writer: String, _ fingerprint: String) -> String { "\(writer)|\(fingerprint)" }
}
