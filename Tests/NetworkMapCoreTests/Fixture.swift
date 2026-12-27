import Foundation

/// Scrubbed replies captured from a real home network, read straight from the `Fixtures` folder.
enum Fixture {
    static let repository = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let folder = repository.appending(path: "Fixtures")

    /// The file's bytes. Files ending in `.hex` hold a binary message written as hexadecimal and come back decoded.
    static func data(_ path: String) throws -> Data {
        let raw = try Data(contentsOf: folder.appending(path: path))
        guard path.hasSuffix(".hex") else { return raw }
        let text = Array(String(decoding: raw, as: UTF8.self).utf8)
        var bytes = Data(capacity: text.count / 2)
        for index in stride(from: 0, to: text.count - 1, by: 2) {
            bytes.append(UInt8(String(decoding: text[index...index + 1], as: UTF8.self), radix: 16) ?? 0)
        }
        return bytes
    }

    static func text(_ path: String) throws -> String { String(decoding: try data(path), as: UTF8.self) }

    /// Paths of the files in one fixture folder, sorted, relative to `Fixtures`.
    static func files(in directory: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: directory).path())
            .sorted().map { "\(directory)/\($0)" }
    }

    /// `address<TAB>value` rows from a fixture table.
    static func table(_ path: String) throws -> [(address: String, value: String)] {
        try text(path).split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t", maxSplits: 1)
            return fields.count == 2 ? (String(fields[0]), String(fields[1])) : nil
        }
    }
}
