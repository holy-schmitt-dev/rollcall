import Foundation
import Testing

@Suite struct FixtureTests {
    @Test func fixturesHoldNoPrivateTerms() throws {
        let list = Fixture.repository.appending(path: "reference/exploration/private-terms.txt")
        guard let terms = try? String(contentsOf: list, encoding: .utf8) else { return }  // only on the capturing Mac
        let words = terms.split(whereSeparator: \.isNewline).map { $0.lowercased() }
        for directory in ["bonjour", "names", "upnp", "web", "router"] {
            for path in try Fixture.files(in: directory) {
                let content = String(decoding: try Fixture.data(path), as: UTF8.self).lowercased()
                for word in words { #expect(!content.contains(word), "\(path) contains a private term") }
            }
        }
    }

    @Test func everyExpectedDeviceIsInTheNeighbourCapture() throws {
        let neighbours = try Fixture.text("neighbours.txt")
        for row in try Fixture.table("expected-kinds.tsv") {
            #expect(neighbours.contains("(\(row.address))"), "\(row.address) is missing from neighbours.txt")
        }
    }
}
