import Foundation

public protocol NeighbourReading: Sendable {
    func read() async throws -> [NeighbourEntry]
}

public struct NeighbourTableUnavailable: Error {}

/// Reads the Mac's table of neighbours. macOS 27 returns it empty to apps, so an empty answer is normal.
public struct LiveNeighbours: NeighbourReading {
    public init() {}

    public func read() async throws -> [NeighbourEntry] {
        guard let text = await SocketKit.offload({ ToolRunner.run("/usr/sbin/arp", ["-an"]) }) else {
            throw NeighbourTableUnavailable()
        }
        return NeighbourTable.parse(text)
    }
}
