import Foundation
@testable import NetworkMapCore

/// Evidence for each captured device, built from the fixtures the same way the scanner builds it live.
enum FixtureEvidence {
    static func byAddress() throws -> [String: [Evidence]] {
        var result: [String: [Evidence]] = [:]

        var assembler = ServiceAssembler()
        var latest: [String: ServiceRecord] = [:]
        for path in try Fixture.files(in: "bonjour") {
            guard let sender = IPv4(String(path.dropLast(4).split(separator: "-").last ?? "")) else { continue }
            for record in assembler.absorb(DNSMessage.records(in: try Fixture.data(path)), from: sender).records {
                latest["\(record.type)|\(record.name)"] = record
            }
        }
        for key in latest.keys.sorted() {
            guard let record = latest[key] else { continue }
            for address in record.addresses { result[address.description, default: []] += EvidenceBuilder.service(record) }
        }

        for path in try Fixture.files(in: "upnp") where path.hasSuffix("-reply.txt") {
            let stem = String(path.dropLast("-reply.txt".count))
            guard let address = IPv4(String(stem.split(separator: "-").last ?? "")),
                  let reply = SSDPReply.parse(try Fixture.data(path))
            else { continue }
            let description = (try? Fixture.data(stem + "-description.xml")).flatMap { UPnPDescription.parse($0) }
            result[address.description, default: []] += EvidenceBuilder.upnp(
                UPnPDevice(address: address, reply: reply, description: description))
        }

        for path in try Fixture.files(in: "names") {
            let address = String(path.dropFirst("names/".count).dropLast(4))
            for record in DNSMessage.records(in: try Fixture.data(path)) {
                guard case .pointer(let name) = record.data else { continue }
                result[address, default: []] += EvidenceBuilder.routerName(name)
                break
            }
        }

        for row in try Fixture.table("ports.tsv") {
            result[row.address, default: []] += EvidenceBuilder.openPorts(row.value.split(separator: ",").compactMap { Int($0) })
        }

        for path in try Fixture.files(in: "web") {
            let stem = path.dropFirst("web/".count).dropLast(4)
            guard let dash = stem.lastIndex(of: "-"), let head = WebHead.parse(try Fixture.data(path)) else { continue }
            result[String(stem[..<dash]), default: []] += EvidenceBuilder.web(head)
        }
        return result
    }
}
