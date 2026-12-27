import Foundation
@testable import NetworkMapCore

// A development tool, not part of the app: asks a writer about every device in a saved inventory and
// prints the brief, the answer as it came back, and whether the check let it through.
//
//   swift run words-probe <inventory.json> apple
//   swift run words-probe <inventory.json> localhost:11434,qwen2.5:7b [only devices whose brief contains this text]

struct Saved: Decodable { let devices: [Device] }

let arguments = CommandLine.arguments
func usage() -> Never {
    print("usage: words-probe <inventory.json | names.txt> apple|<address>,<model> [text a brief must contain]")
    exit(2)
}
guard arguments.count >= 3, let data = FileManager.default.contents(atPath: arguments[1]) else { usage() }

// A names file has one "name<TAB>kind" a line ("-" for a name that gives nothing away). It shows what a
// writer makes of names the app's own rules do not know: right, wrong, or nothing.
var devices: [Device] = []
var expected: [String: DeviceKind?] = [:]
var knownToRules: [String] = []
if arguments[1].hasSuffix(".txt") {
    for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
        let parts = line.split(separator: "\t").map(String.init)
        guard let name = parts.first, !name.isEmpty else { continue }
        let evidence = [Evidence(source: .routerName, key: "name", value: name + ".lan")]
        if let verdict = KindRules.kind(from: evidence) {
            knownToRules.append("\(name) (\(verdict.kind))")
            continue
        }
        devices.append(Device(
            id: name, evidence: evidence,
            maker: MakerResolver.maker(hardwareAddress: nil, evidence: evidence, registry: .bundled),
            deviceName: name.replacingOccurrences(of: "-", with: " "), firstSeen: Date(), lastSeen: Date()))
        expected[name] = parts.count > 1 ? DeviceKind(rawValue: parts[1]) : nil
    }
} else if let saved = try? JSONDecoder().decode(Saved.self, from: data) {
    devices = saved.devices
} else {
    usage()
}

let writer: any DeviceWriter
if arguments[2] == "apple" {
    print("Apple's model:", AppleModelStatus.current.sentence)
    writer = AppleWriter()
} else {
    let parts = arguments[2].split(separator: ",", maxSplits: 1).map(String.init)
    guard parts.count == 2, let address = ModelServerAddress(parts[0]) else {
        print("not an address on this Mac or this network:", arguments[2])
        exit(2)
    }
    print("models there:", await ModelServer.models(at: address) ?? ["none: nothing answered like a model server"])
    writer = ServerWriter(address: address, model: parts[1])
}
let only = arguments.count > 3 ? arguments[3].lowercased() : nil

var asked = 0, accepted = 0, refused = 0, failed = 0, guesses: [String] = []
let began = Date()
var right: [String] = [], wrong: [String] = [], nothing: [String] = []
for device in devices {
    let brief = DeviceBrief(device)
    guard brief.isWorthAsking else { continue }
    if let only, !brief.text.lowercased().contains(only) { continue }
    asked += 1
    print("\n— \(brief.lines.joined(separator: " | "))")
    let started = Date()
    do {
        let raw = try await writer.tell(brief)
        let seconds = String(format: "%.1f s", Date().timeIntervalSince(started))
        let telling = TellingCheck.accept(raw, for: brief, writer: writer.label)
        let said = "kind=\(raw.kind ?? "-") because=\(raw.because ?? "-")"
        if let telling {
            accepted += 1
            if let kind = telling.kind { guesses.append("\(kind)") }
            print("  ✓ \(seconds) \(said)\(telling.kind == nil ? "" : " (taken)") used=\(telling.used)  \(telling.sentences)")
        } else {
            refused += 1
            print("  ✗ refused \(seconds) \(said)  \(raw.sentences)")
        }
        if let want = expected[device.id] {
            if let took = telling?.kind {
                if took == want { right.append(device.id) } else { wrong.append("\(device.id) → \(took)") }
            } else {
                nothing.append(device.id)
            }
        }
    } catch {
        failed += 1
        print("  ! failed: \(error)")
        if expected[device.id] != nil { nothing.append(device.id) }
    }
}
print("\nasked \(asked), accepted \(accepted), refused \(refused), failed \(failed), kinds taken \(guesses), \(Int(Date().timeIntervalSince(began))) s")
if !expected.isEmpty {
    let gaveAway = expected.values.filter { $0 != nil }.count
    print("names the rules already know: \(knownToRules.count)  \(knownToRules.joined(separator: ", "))")
    print("names put to the writer: \(expected.count), of which \(gaveAway) name a kind of product")
    print("right: \(right.count)  \(right.joined(separator: ", "))")
    print("wrong: \(wrong.count)  \(wrong.joined(separator: ", "))")
    print("nothing taken: \(nothing.count)  \(nothing.joined(separator: ", "))")
}
