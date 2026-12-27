import Foundation
import Testing
@testable import NetworkMapCore

/// Everything the app sends comes from one folder, so that folder is the whole audit.
@Suite struct RequestAuditTests {
    static let tokens = [
        "URLSession", "NWConnection", "NWBrowser", "DNSService", "socket(", "Process(", "NSAppleScript", "osascript",
        "administrator privileges", "PrivateCloudCompute",
    ]

    private func swiftFiles(under folder: URL) -> [URL] {
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return all.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
    }

    private func tokens(in file: URL) throws -> [String] {
        let text = try String(contentsOf: file, encoding: .utf8)
        return Self.tokens.filter(text.contains)
    }

    @Test func nothingOutsideTheDiscoveryFolderCanReachTheNetworkOrRunAProgram() throws {
        let sources = Fixture.repository.appending(path: "Sources")
        var outside = 0
        var inside = 0
        for file in swiftFiles(under: sources) {
            let found = try tokens(in: file)
            if file.path.contains("/Sources/NetworkMapCore/Discovery/") {
                inside += found.count
            } else {
                outside += 1
                #expect(found.isEmpty, "\(file.lastPathComponent) uses \(found.joined(separator: ", ")) outside Discovery")
            }
        }
        #expect(outside > 20)
        #expect(inside > 0, "the search should at least find the calls in Discovery")
    }

    @Test func everyFileThatSendsIsInTheRequestsDocument() throws {
        let document = try String(contentsOf: Fixture.repository.appending(path: "docs/requests.md"), encoding: .utf8)
        let discovery = Fixture.repository.appending(path: "Sources/NetworkMapCore/Discovery")
        for file in swiftFiles(under: discovery) {
            #expect(document.contains(file.lastPathComponent), "\(file.lastPathComponent) is missing from docs/requests.md")
        }
        for port in NetworkScanner.ports {
            #expect(document.contains(" \(port),") || document.contains(" \(port)."), "port \(port) is missing from docs/requests.md")
        }
    }
}

/// The one thing the app does with admin rights, and only when the user asks for it.
@Suite struct AdminReadTests {
    @Test func theOnlyCommandRunWithAdminRightsReadsTheNeighbourTable() {
        // Fixed text: nothing from the network or from the user is ever put into it.
        #expect(AdminRead.script.hasPrefix(#"do shell script "/usr/sbin/arp -an" with prompt ""#))
        #expect(AdminRead.script.hasSuffix(#"" with administrator privileges"#))
        #expect(AdminRead.script.filter { $0 == "\"" }.count == 4)
        #expect(AdminRead.prompt.contains("Nothing is installed"))
        // The password prompt names the app as people know it.
        #expect(AdminRead.prompt.hasPrefix("Roll Call wants to read"))
    }

    @Test func whatComesBackIsReadLikeTheOrdinaryTable() {
        // AppleScript hands lines back separated by carriage returns.
        let lines = [
            "? (192.168.1.20) at d0:3f:27:0:0:1 on en0 ifscope [ethernet]",
            "? (192.168.1.21) at (incomplete) on en0 ifscope [ethernet]",
            "? (192.168.1.255) at ff:ff:ff:ff:ff:ff on en0 ifscope [ethernet]",
            "? (192.168.1.30) at 7c:78:b2:0:0:2 on en0 ifscope [ethernet]",
        ]
        for separator in ["\r", "\n", "\r\n"] {
            let entries = AdminRead.entries(from: lines.joined(separator: separator))
            #expect(entries.map(\.address) == [ip(".20"), ip(".30")], "\(separator.debugDescription)")
            #expect(entries.first?.hardwareAddress?.description == "d0:3f:27:00:00:01")
        }
        #expect(AdminRead.entries(from: "") == [])
        #expect(AdminRead.entries(from: "arp: not allowed") == [])
    }

    @Test func aReadThatWasRefusedOrCameBackEmptyIsNothing() {
        // The tool could not be started, the password prompt was cancelled, or macOS gave nothing back.
        #expect(AdminRead.read(nil) == nil)
        #expect(AdminRead.read("") == nil)
        #expect(AdminRead.read("? (192.168.1.21) at (incomplete) on en0 ifscope [ethernet]") == nil)
        #expect(AdminRead.read("? (192.168.1.20) at d0:3f:27:0:0:1 on en0 ifscope [ethernet]")?.map(\.address) == [ip(".20")])
    }

    @Test func theCommandIsHandedOverAsOneArgumentNeverThroughAShell() {
        #expect(AdminRead.tool == "/usr/bin/osascript")
        #expect(AdminRead.arguments == ["-e", AdminRead.script])
    }
}
