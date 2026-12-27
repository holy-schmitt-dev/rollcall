#if DEBUG
import AppKit
import SwiftUI
import NetworkMapCore

/// Development builds only: how long the desk takes to draw one frame.
final class FrameTimes: @unchecked Sendable {
    static let shared = FrameTimes()
    private let lock = NSLock()
    private var count = 0
    private var total = 0.0
    private var worst = 0.0

    func add(_ seconds: Double) {
        lock.withLock {
            count += 1
            total += seconds
            worst = max(worst, seconds)
        }
    }

    /// Frames drawn since the last reading, their mean and their worst, in milliseconds.
    func read() -> String {
        lock.withLock {
            defer { (count, total, worst) = (0, 0, 0) }
            guard count > 0 else { return "0 frames" }
            return String(format: "%d frames, mean %.2f ms, worst %.2f ms", count, total / Double(count) * 1000, worst * 1000)
        }
    }
}

/// Development builds only (`--every-machine yes`): every kind of machine with its name, for looking over the set.
struct EveryMachine: View {
    static let added: [DeviceKind] = [.printer, .speaker, .console, .desktop, .storage, .watch, .hub, .vacuum, .laundry, .lightSwitch, .display, .litterBox, .petFeeder]

    var body: some View {
        let first = DeviceKind.choices.filter { !Self.added.contains($0) } + [.unknown]
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionLabel(text: "New in the app: kinds the canvas did not have", accent: true)
                grid(Self.added)
                SectionLabel(text: "From the canvas")
                grid(first)
            }
            .padding(28)
        }
        .background(Theme.paper)
    }

    private func grid(_ kinds: [DeviceKind]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 5), spacing: 14) {
            ForEach(kinds, id: \.self) { kind in
                VStack(spacing: 8) {
                    MachineIcon(kind: kind, size: 120, facing: DebugCapture.facing)
                    Text(kind == .unknown ? "unknown" : kind.noun).font(Theme.label(11)).tracking(1).foregroundStyle(Theme.muted)
                    HStack(spacing: 10) {
                        MachineIcon(kind: kind, size: 34)
                        MachineIcon(kind: kind, size: 34, dimmed: true)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            }
        }
    }
}

/// Development builds only: lets a build be checked with nobody at the keyboard. Launch arguments:
/// `--capture <folder>` writes a picture of the window and the list as text, `--capture-at 10,40`
/// says when (seconds), `--select <address>` picks a device, `--rename <address>=<name>` names one, `--brand <address>=<brand>` says who made one, `--technical yes` opens the technical
/// details (`yes`), `--naming yes` opens the picked device's name boxes, `--size 620x700` sizes the window
/// and `--quit-after <seconds>` closes the app.
@MainActor
enum DebugCapture {
    /// `--facing 1`: the every-machine sheet shows each machine from that many quarter turns round.
    static var facing: Int {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--facing").flatMap { $0 + 1 < arguments.count ? Int(arguments[$0 + 1]) : nil } ?? 0
    }

    /// `--settings yes`: the main window shows the settings instead, so they can be captured.
    static var showsSettings: Bool {
        let arguments = CommandLine.arguments
        return arguments.firstIndex(of: "--settings").map { $0 + 1 < arguments.count && arguments[$0 + 1] == "yes" } ?? false
    }

    /// `--settings-check localhost:11434`: the settings open on "Another local model" and check that address.
    static var settingsAddress: String? {
        let arguments = CommandLine.arguments
        return arguments.firstIndex(of: "--settings-check").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }

    static var showsEveryMachine: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--every-machine").map { $0 + 1 < arguments.count && arguments[$0 + 1] == "yes" } ?? false
    }

    static func prepare(_ model: ScanModel) {
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        // Every flag takes a value: macOS reads a launch argument that stands alone as a file to open,
        // and an app launched to open a file shows no window of its own.
        // `--writer apple` or `none` chooses who puts devices into words, made-up devices included.
        model.writerOverride = value("--writer")
        // `--appearance light` or `dark` shows that look whatever the Mac is set to.
        if let look = value("--appearance") { NSApp.appearance = NSAppearance(named: look == "light" ? .aqua : .darkAqua) }
        // `--turns 1` starts with the desk a quarter turn round; `--turn-at 12` turns it once more at that second.
        if let turns = value("--turns").flatMap({ Int($0) }) { model.moveCamera(glide: false) { $0.turn(by: turns) } }
        if let seconds = value("--turn-at").flatMap({ Double($0) }) {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                model.moveCamera(glide: true) { $0.turn(by: Int(value("--turn-by") ?? "1") ?? 1) }
            }
        }
        // `--zoom 2.5` and `--pan 120,-40` start with the desk brought closer and moved.
        if let zoom = value("--zoom").flatMap({ Double($0) }) {
            let pan = (value("--pan") ?? "0,0").split(separator: ",").compactMap { Double($0) }
            model.moveCamera(glide: false) {
                $0.zoom(by: zoom, at: DeskPoint(0, 0), width: 0, height: 0)
                $0.pan(x: pan.first ?? 0, y: pan.last ?? 0, width: 100_000, height: 100_000)
            }
        }
        if let count = value("--demo").flatMap({ Int($0) }) {
            var devices = demoDevices(count)
            // `--demo-away 3`: the last that many made-up devices have not been heard from for a while.
            if let away = value("--demo-away").flatMap({ Int($0) }) {
                let ages: [TimeInterval] = [3 * 86_400, 5 * 3600, 40 * 60]
                for (offset, index) in devices.indices.suffix(away).enumerated() {
                    devices[index].lastSeen = Date().addingTimeInterval(-ages[offset % ages.count])
                    devices[index].lastReplyMs = nil
                }
            }
            // `--demo-history yes`: the made-up devices get a made-up past.
            if value("--demo-history") != nil { model.adoptHistory(demoHistory(devices)) }
            // `--demo-first 1`: the way a real network comes in: that many devices at once, the rest a moment later.
            if let first = value("--demo-first").flatMap({ Int($0) }) {
                model.showDemo(Array(devices.prefix(first)))
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    model.showDemo(devices)
                }
            } else if value("--demo-notes") != nil {
                // `--demo-notes yes`: a looked-over network with something to say: open ports, this Mac sharing, web pages.
                let (noted, router, mac) = demoNotes(devices)
                model.showDemo(noted, lookedOver: .lookClosely, router: router, thisMac: mac)
            } else {
                model.showDemo(devices)
            }
            // `--demo-arrive 4`: after that many seconds the made-up network counts as looked over and two more devices turn up.
            if let seconds = value("--demo-arrive").flatMap({ Double($0) }) {
                Task {
                    try? await Task.sleep(for: .seconds(seconds / 2))
                    model.showDemo(devices, lookedOver: .lookClosely)
                    try? await Task.sleep(for: .seconds(seconds / 2))
                    let now = Date()
                    let late = [("Acme", DeviceKind.printer, 240), (nil, DeviceKind.unknown, 241)].map { maker, kind, last in
                        Device(
                            id: "late-\(last)", addresses: IPv4("192.168.1.\(last)").map { [$0] } ?? [], maker: maker, kind: kind,
                            firstSeen: now, lastSeen: now, lastReplyMs: 20)
                    }
                    model.showDemo(devices + late, lookedOver: .lookClosely)
                }
            }
        }
        // `--demo-live 1.5`: every so many seconds the made-up network does something: some devices answer, one
        // goes quiet or comes back, one turns up, one is recognised, one leaves.
        if let count = value("--demo").flatMap({ Int($0) }), let pace = value("--demo-live").flatMap({ Double($0) }) {
            Task {
                var devices = demoDevices(count)
                var round = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(pace))
                    round += 1
                    let now = Date()
                    for index in devices.indices where devices[index].lastReplyMs != nil && (index + round) % 3 == 0 {
                        devices[index].lastSeen = now
                        devices[index].lastReplyMs = Double(6 + (index * 53 + round * 17) % 380)
                    }
                    switch round % 6 {
                    case 1:
                        devices.append(Device(
                            id: "live-\(round)", addresses: IPv4("192.168.9.\(round % 250 + 1)").map { [$0] } ?? [],
                            maker: round % 12 == 1 ? "Acme" : nil, kind: round % 12 == 1 ? .speaker : .unknown, firstSeen: now,
                            lastSeen: now, lastReplyMs: 30))
                    case 2:
                        if let index = devices.indices.first(where: { devices[$0].lastReplyMs != nil && $0 % 5 == round % 5 }) {
                            devices[index].lastReplyMs = nil
                        }
                    case 3:
                        if let index = devices.indices.first(where: { devices[$0].lastReplyMs == nil }) {
                            devices[index].lastReplyMs = 40
                            devices[index].lastSeen = now
                        }
                    case 4:
                        // Recognised, and known by another id from now on, as a device found by its address is
                        // once it gives a name.
                        if let index = devices.indices.last(where: { devices[$0].kind == .unknown }) {
                            devices[index].kind = .camera
                            devices[index].maker = "Wyze"
                            devices[index].id = "named-\(round)"
                        }
                    case 5:
                        if devices.count > 3 { devices.remove(at: devices.count - 2) }
                    default: break
                    }
                    model.showDemo(devices, lookedOver: .lookClosely)
                }
            }
        }
        if let tray = value("--filter") {
            Task {
                try? await Task.sleep(for: .seconds(1))
                model.filter = tray
            }
        }
        // `--technical no` closes the technical details, which are open unless told otherwise.
        if let technical = value("--technical") { model.showTechnical = technical == "yes" }
        model.namingStartsOpen = value("--naming") == "yes"
        // `--away yes`: the view brings up the devices that are away. `--away 30`: after that many seconds.
        if let away = value("--away") {
            Task {
                try? await Task.sleep(for: .seconds(Double(away) ?? 1.2))
                model.showsAway = true
            }
        }
        // `--lens routerPorts`: that "Worth a look" finding opens, with its devices lit on the desk.
        // `--lens-at 30`: after that many seconds, for a real network whose findings take a while to come in.
        if let lens = value("--lens") {
            let wait = value("--lens-at").flatMap { Double($0) } ?? 1.2
            Task {
                try? await Task.sleep(for: .seconds(wait))
                model.openNote = lens
            }
        }
        // `--notes yes`: in a narrow window, bring up what is worth a look.
        if value("--notes") != nil {
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                model.toggleNotes()
            }
        }
        if let size = value("--size")?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 {
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                NSApp.windows.first { $0.isVisible }?.setContentSize(NSSize(width: size[0], height: size[1]))
            }
        }
        let select = value("--select")
        if let rename = value("--rename")?.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false), rename.count == 2 {
            Task {
                try? await Task.sleep(for: .seconds(8))
                model.select(address: String(rename[0]))
                if let device = model.selected { model.rename(device, to: String(rename[1])) }
            }
        }
        if let brand = value("--brand")?.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false), brand.count == 2 {
            Task {
                try? await Task.sleep(for: .seconds(8))
                model.select(address: String(brand[0]))
                if let device = model.selected { model.setMaker(device, to: String(brand[1])) }
            }
        }
        if let folder = value("--capture") {
            let times = (value("--capture-at") ?? "15").split(separator: ",").compactMap { Double($0) }
            for (index, time) in times.enumerated() {
                Task {
                    try? await Task.sleep(for: .seconds(time))
                    if let select { model.select(address: select) }
                    try? await Task.sleep(for: .milliseconds(700))
                    capture(model, to: URL(fileURLWithPath: folder), name: "shot-\(index)")
                }
            }
        }
        if let seconds = value("--quit-after").flatMap({ Double($0) }) {
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                NSApp.terminate(nil)
            }
        }
    }

    /// Made-up devices: 44 gives the mix of the home this was built in, any other number a crowd of every kind.
    /// A made-up fortnight: the app was closed for two of the days, every third device was away for three
    /// days and came back today, and every third turned up two days ago.
    static func demoHistory(_ devices: [Device], now: Date = Date()) -> PresenceKeeper {
        var keeper = PresenceKeeper()
        let calendar = Calendar.current
        var heard: [String: Date] = [:]
        for back in (0...13).reversed() where back != 5 && back != 6 {
            // Half an hour of looking each evening; today, the half hour up to now.
            let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now.addingTimeInterval(Double(-back) * 86_400)) ?? now
            let start = back == 0 ? now.addingTimeInterval(-33 * 60) : evening
            for minute in 0...32 {
                let moment = start.addingTimeInterval(Double(minute) * 60)
                let seen = devices.enumerated().compactMap { index, device -> Device? in
                    let first = index % 3 == 2 ? 2 : 13
                    let away = index % 3 == 1 && (1...3).contains(back)
                    guard back <= first else { return nil }
                    if !away { heard[device.id] = moment }
                    guard let last = heard[device.id] else { return nil }
                    let born = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now.addingTimeInterval(Double(-first) * 86_400)) ?? now
                    return Device(id: device.id, firstSeen: born, lastSeen: last)
                }
                keeper.take(seen, looking: true, at: moment, calendar: calendar)
            }
        }
        return keeper
    }

    static func demoDevices(_ count: Int) -> [Device] {
        let now = Date()
        func device(_ n: Int, _ maker: String?, _ kind: DeviceKind, _ name: String? = nil) -> Device {
            Device(
                id: "demo-\(n)", addresses: IPv4("192.168.\(1 + n / 250).\(1 + n % 250)").map { [$0] } ?? [], maker: maker,
                kind: kind, deviceName: name, firstSeen: now, lastSeen: now,
                lastReplyMs: n % 9 == 4 ? nil : Double(8 + (n * 37) % 240))
        }
        guard count == 44 else {
            let kinds = DeviceKind.choices + [.unknown, .unknown, .unknown]
            let makers: [String?] = ["Acme", "Globex", "Initech", nil, "Umbrella", "Hooli", nil, "Stark", "Wonka", "Tyrell", "Soylent"]
            return (0..<count).map { device($0, makers[($0 * 7) % makers.count], kinds[($0 * 13) % kinds.count]) }
        }
        var mix: [(String?, DeviceKind, String?)] = Array(repeating: ("Linksys", .router, "Mesh node"), count: 5)
        mix += [("Wyze", .camera, "Porch cam"), ("Wyze", .plug, "Outdoor plug"), ("Wyze", .bulb, "Colour bulb"), ("Wyze", .chime, "Chime")]
        mix += [("Bosch", .oven, "Oven"), ("Bosch", .fridge, "Fridge"), ("Bosch", .dishwasher, "Dishwasher")]
        mix += [("Apple", .setTopBox, "Family Room"), ("Apple", .tablet, "Tablet"), ("Apple", .phone, "Phone"), ("Apple", .laptop, "Laptop")]
        mix += [("Sony", .television, "Family room TV"), ("Ting", .sensor, "Ting"), ("myQ", .garage, "Garage"), (nil, .phone, nil), (nil, .doorbell, nil)]
        mix += Array(repeating: (nil, .unknown, nil), count: 44 - mix.count)
        return mix.enumerated().map { device($0.offset, $0.element.0, $0.element.1, $0.element.2) }
    }

    /// Made-up findings on top of made-up devices, to see the notes: the fourth-last named device is this Mac
    /// and shares files, two devices have a web page, and the router has let two ports through.
    static func demoNotes(_ devices: [Device]) -> ([Device], RouterReport, [IPv4]) {
        func with(_ device: Device, _ evidence: [Evidence]) -> Device {
            Device(
                id: device.id, addresses: device.addresses, evidence: evidence, maker: device.maker, kind: device.kind,
                deviceName: device.deviceName, firstSeen: device.firstSeen, lastSeen: device.lastSeen, lastReplyMs: device.lastReplyMs)
        }
        var noted = devices
        let mac = noted.firstIndex { $0.kind == .laptop }
        if let mac {
            noted[mac] = with(noted[mac], ["_smb._tcp", "_ssh._tcp"].map { Evidence(source: .bonjour, key: "type", value: $0) })
        }
        for index in noted.indices where noted[index].kind == .router || noted[index].kind == .garage {
            noted[index] = with(noted[index], [Evidence(source: .web, key: "title", value: "Welcome")])
        }
        let target = noted.first { $0.kind == .television }?.addresses.first
        let router = RouterReport(connected: true, mappings: [
            PortMapping(externalPort: 32400, internalPort: 32400, internalClient: target, proto: "tcp", description: "media"),
            PortMapping(externalPort: 51413, internalPort: 51413, internalClient: IPv4("192.168.1.240"), proto: "udp", description: ""),
        ])
        return (noted, router, mac.map { noted[$0].addresses } ?? [])
    }

    private static func capture(_ model: ScanModel, to folder: URL, name: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var lines = [
            "state\t\(model.state)", "network\t\(model.remembersNames ? "named" : "unnamed")", "summary\t\(model.summaryLine)",
            "desk\t\(FrameTimes.shared.read())",
            "here\t\(model.roster.here.count)", "away\t\(model.roster.away.count)", "onDesk\t\(model.deskCount)",
            "stage\t\(model.stage.tracks.count) machines, \(model.stage.tracks.filter(\.isLeaving).count) leaving, "
                + "\(model.stage.trays.count) trays, \(model.stage.trays.filter(\.isLeaving).count) leaving",
        ]
        lines += model.sortedRows.map { row in
            [row.address, row.name, row.brand, "\(row.kind)", row.answersIn, row.says].joined(separator: "\t")
        }
        // What the writer said, by the address the list shows for the device.
        lines += model.toldLines
        lines += model.noteLines
        try? lines.joined(separator: "\n").write(to: folder.appending(path: name + ".tsv"), atomically: true, encoding: .utf8)
        // The content's parent is the window's own frame, which also holds the three window buttons.
        guard let content = NSApp.windows.first(where: { $0.isVisible })?.contentView,
              let view = Optional(content.superview ?? content),
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
    }
}
#endif
