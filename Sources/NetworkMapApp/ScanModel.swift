import Foundation
import Observation
import SwiftUI
import NetworkMapCore

/// What the window shows: the scanner's latest picture, worded and sorted, plus what is selected.
@MainActor @Observable
final class ScanModel {
    enum SortKey { case name, brand, address, reply, says }

    private(set) var rows: [DeviceRow] = []
    /// Where every machine stands on the desk.
    /// The desk as it stands on screen: `layout` seen from the side the camera has turned it to.
    private(set) var deskScene = DeskLayout.scene(for: [])
    /// The desk as it was laid out, before any turn.
    @ObservationIgnored private var layout = DeskLayout.scene(for: [])
    /// The desk over time: what every machine is in the middle of.
    private(set) var stage = DeskStage()
    private(set) var state: ScanState = .listening
    private(set) var networkID: NetworkID?
    private(set) var hasPicture = false
    private(set) var sortKey: SortKey = .address
    private(set) var ascending = true
    /// Picking a device takes it off the New tray: it is no longer news.
    var selectedID: String? {
        didSet {
            guard selectedID != oldValue, !applying else { return }
            // The picked device is described before the rest.
            narrate()
            // A picked device keeps its machine even when it is away, so the desk may gain or lose one.
            guard let device = selected, arrivals.isNew(device) else { return rebuildDesk() }
            arrivals.pick(device)
            saveArrivals()
            rebuildDesk()
        }
    }
    /// Open by default (owner's call, 2026-12-26): the button collapses them.
    var showTechnical = true
    /// For pictures of the app only (`--naming yes`): a picked device opens with its name boxes showing.
    var namingStartsOpen = false
    /// The tray picked in the brand filter, if any: its machines stand out on the desk and the list shows only them.
    var filter: String? {
        didSet {
            guard filter != oldValue else { return }
            // One thing lights the desk at a time: a brand, an open finding, or those away.
            if filter != nil, openNote != nil { openNote = nil }
            if filter != nil, showsAway { showsAway = false }
            if !applying { refreshStage() }
        }
    }
    /// The view shows who is here. Turned on, it brings up those away instead: the list holds only them,
    /// and their machines come back onto the desk and stand out while everyone else steps back.
    var showsAway = false {
        didSet {
            guard showsAway != oldValue else { return }
            if showsAway {
                filter = nil
                openNote = nil
            }
            if !applying { rebuildDesk() }
        }
    }
    /// Who is here and who is away, of the devices the app still shows.
    var roster: Roster { Roster(rows) }
    /// The "Worth a look" finding that is open, if any. Its devices are lit on the desk and the rest step
    /// back, for as long as the findings are on screen.
    var openNote: String? {
        didSet {
            guard openNote != oldValue else { return }
            if openNote != nil, filter != nil { filter = nil }
            if openNote != nil, showsAway { showsAway = false }
            if !applying { refreshStage() }
        }
    }
    /// How many views are showing the findings right now. A finding left open lights nothing once they are away.
    @ObservationIgnored private var notesOnScreen = 0

    func notesAppeared() {
        notesOnScreen += 1
        if notesOnScreen == 1, openNote != nil { refreshStage() }
    }

    func notesDisappeared() {
        notesOnScreen = max(0, notesOnScreen - 1)
        if notesOnScreen == 0, openNote != nil { refreshStage() }
    }

    /// The devices the open finding is about, while the findings are on screen.
    private var spotlight: Set<String>? {
        if showsAway { return Set(roster.away.map(\.id)) }
        guard notesOnScreen > 0, let openNote, let note = notes.first(where: { $0.id == openNote }) else { return nil }
        return Set(note.devices)
    }
    /// While a new picture of the network is being taken in, the desk is told once, at the end.
    @ObservationIgnored private var applying = false
    /// Devices that are known by another id since the last picture, until the desk has been told.
    @ObservationIgnored private var renamed: [String: String] = [:]
    /// What the desk was last laid out for.
    @ObservationIgnored private var deskItems: [DeskItem]?
    @ObservationIgnored private var arrivals = NewArrivals()
    @ObservationIgnored private var arrivalsNetwork: NetworkID?
    @ObservationIgnored private var trayOf: [String: String] = [:]

    private var devices: [Device] = []
    /// "Worth a look": what stands out on this network.
    private(set) var notes: [Note] = []
    /// The comings and goings seen on this network, and the days each device was here.
    private(set) var presence = PresenceLog()
    @ObservationIgnored private var keeper = PresenceKeeper()
    @ObservationIgnored private var historyNetwork: NetworkID?
    @ObservationIgnored private var historyLoading = false
    /// What the last picture said beside the devices: the router's answer about open ports, this Mac's
    /// own addresses, and whether a close look has been all the way round.
    @ObservationIgnored private var router: RouterReport?
    @ObservationIgnored private var thisMac: Set<IPv4> = []
    /// The network this Mac is on, for telling whether a model server's address is on it.
    private(set) var subnet: Subnet?
    @ObservationIgnored private var lookedClosely = false
    /// In a narrow window the notes share the pane under the list with a picked device: whether they are up.
    private(set) var showsNotes = false
    /// True while the macOS password prompt for reading hardware addresses is up.
    private(set) var findingMakers = false
    /// What the last such read came to, in a sentence.
    private(set) var makersFound: String?
    /// What the scanner reported, before a writer's guess at an unidentified device's kind is put on.
    @ObservationIgnored private var scanned: [Device] = []
    /// What the chosen writer has said about each device, by device id.
    private(set) var tellings: [String: Telling] = [:]
    @ObservationIgnored private let narrator = Narrator(cache: .standard)
    @ObservationIgnored private var narrating = false
    @ObservationIgnored private var scanning = false
    /// Development only: `apple`, or `none` for the app's own wording. Nil means the usual choice.
    @ObservationIgnored var writerOverride: String?
    /// Who writes the descriptions: the owner's choice in Settings.
    private(set) var writerChoice = WriterChoice.load(from: .standard)
    @ObservationIgnored private let scanner = NetworkScanner(sources: .live, registry: .bundled, store: InventoryStore.standard)
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// The owner's own label for this network. Nothing the app does depends on it.
    private(set) var isMine = false

    var level: ScanLevel { state == .lookingClosely ? .lookClosely : .listen }
    var selected: Device? { selectedID.flatMap { id in devices.first { $0.id == id } } }
    var remembersNames: Bool { networkID?.isStrong == true }

    var summaryLine: String {
        guard hasPicture else { return "Looking around…" }
        let here = roster.here
        let quiet = here.count - here.filter(\.isAnswering).count
        switch here.count {
        case 0: return state == .listening ? "Nothing has announced itself yet." : "Nothing found yet."
        case 1: return quiet == 0 ? "1 device here now." : "1 device here now. It isn't answering."
        default: return "\(here.count) devices here now." + (quiet == 0 ? "" : quiet == 1 ? " 1 isn't answering." : " \(quiet) aren't answering.")
        }
    }

    /// How many machines stand on the desk.
    var deskCount: Int { deskItems?.count ?? 0 }

    var sortedRows: [DeviceRow] {
        let order = ["Model and software", "Maker and model", "A name", "Its type", "Nothing"]
        func rank(_ row: DeviceRow) -> Int { order.firstIndex(of: row.says) ?? order.count }
        let rows = roster.listed(showingAway: showsAway)
        let sorted: [DeviceRow]
        switch sortKey {
        case .address: sorted = rows
        case .name: sorted = rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .brand: sorted = rows.sorted { ($0.brand.lowercased(), $0.addressOrder) < ($1.brand.lowercased(), $1.addressOrder) }
        case .reply: sorted = rows.sorted { ($0.replyOrder, $0.addressOrder) < ($1.replyOrder, $1.addressOrder) }
        case .says: sorted = rows.sorted { (rank($0), $0.addressOrder) < (rank($1), $1.addressOrder) }
        }
        let shown = showsAway ? sorted : filter.map { tray in sorted.filter { trayOf[$0.id] == tray } } ?? sorted
        return ascending ? shown : shown.reversed()
    }

    /// The tray a device stands on.
    func tray(of id: String) -> String? { trayOf[id] }

    private func rebuildDesk() {
        let roster = roster
        // With nobody away any more there is nothing to bring up.
        if showsAway, roster.away.isEmpty { showsAway = false }
        let onDesk = roster.onDesk(showingAway: showsAway, picked: selectedID)
        let level = level
        let items = devices.filter { onDesk.contains($0.id) }.map { device in
            DeskItem(
                id: device.id, maker: device.maker, kind: device.effectiveKind, isNew: arrivals.isNew(device, during: level),
                order: device.addresses.min()?.value ?? .max)
        }
        // Most pictures of the network change nothing about where things stand, only who answered: the desk
        // is laid out again only when its devices have changed.
        if items != deskItems {
            deskItems = items
            layout = DeskLayout.scene(for: items)
            deskScene = layout.turned(camera.turns)
            trayOf = Dictionary(deskScene.spots.map { ($0.id, $0.tray) }, uniquingKeysWith: { first, _ in first })
            if let filter, !deskScene.trays.contains(where: { $0.id == filter && $0.count > 0 }) { self.filter = nil }
        }
        refreshStage()
        refreshNotes()
    }

    private func refreshNotes() {
        let level = level
        let new = Set(devices.filter { arrivals.isNew($0, during: level) }.map(\.id))
        // Back within the last day from a day or more away.
        let back = presence.returns(since: Date().addingTimeInterval(-86_400), awayAtLeast: 86_400)
        // What stands out is about who is here: a device that is away is not "not answering", it is gone.
        let moment = Date()
        let next = Notes.notes(
            for: devices.filter { !$0.isAway(at: moment) }, router: router, thisMac: thisMac, new: new,
            lookedClosely: lookedClosely, back: back)
        guard next != notes else { return }
        notes = next
        // An open finding that is gone closes; one that is about other devices now lights those.
        guard let openNote else { return }
        if next.contains(where: { $0.id == openNote }) { refreshStage() } else { self.openNote = nil }
    }

    /// The narrow window's "Worth a look" button: brings the notes up, in place of a picked device, or puts them away.
    func toggleNotes() {
        if selectedID != nil {
            selectedID = nil
            showsNotes = true
        } else {
            showsNotes.toggle()
        }
    }

    /// Brings the notes up in place of a picked device.
    func showNotes() {
        selectedID = nil
        showsNotes = true
    }

    /// What to call each of these devices where they are listed side by side.
    func labels(for ids: [String]) -> [(id: String, label: String)] { Notes.labels(for: ids, in: devices) }

    /// The device a note points at, for its picture.
    func device(_ id: String) -> Device? { devices.first { $0.id == id } }

    /// Whether there are devices whose maker could be found by reading the hardware addresses macOS
    /// hides from apps. Only while looking closely: the read fills in what a close look could not.
    var canFindMakers: Bool {
        level == .lookClosely && devices.contains { $0.maker == nil && $0.hardwareAddress == nil }
    }

    /// Asks macOS to read this Mac's own table of hardware addresses, once, behind its password prompt.
    func findMakers() {
        #if DEBUG
        guard !isDemo else { return }
        #endif
        guard !findingMakers else { return }
        findingMakers = true
        makersFound = nil
        let scanner = scanner
        Task { [weak self] in
            var gained: Int?
            if let entries = await AdminRead.neighbours() { gained = await scanner.absorb(neighbours: entries) }
            self?.findingMakers = false
            self?.makersFound = Notes.makersSentence(gained: gained)
        }
    }

    /// Tells the desk how things stand now; it works out what has to move, flash, fade or turn.
    private func refreshStage(turned quarters: Int = 0) {
        let answering = Set(rows.filter(\.isAnswering).map(\.id))
        var facts: [String: MachineFacts] = [:]
        for device in devices {
            facts[device.id] = MachineFacts(
                answering: answering.contains(device.id), replyMs: device.lastReplyMs, lastSeen: device.lastSeen,
                kind: device.effectiveKind)
        }
        stage.update(
            scene: deskScene, facts: facts, selected: selectedID, filter: filter, spotlight: spotlight, renamed: renamed,
            turned: quarters, at: Date())
        renamed = [:]
    }

    /// The machine under the pointer, or none.
    /// How the user has moved the desk: closer, across, round.
    private(set) var camera = DeskCamera()
    /// Whether the last move eases on screen (a button was pressed) or follows the hand (a pinch or a drag).
    private(set) var cameraGlides = false

    /// Where the desk was before picking a machine brought it in, so letting go can put it back.
    private var deskFocus = DeskFocus()

    /// Brings the desk in on the picked machine, drawn at `point` of a view this size when the whole desk
    /// shows. With no point nothing is picked, and the desk goes back to where it was.
    func focusDesk(on point: DeskPoint?, width: Double, height: Double) {
        moveCamera(glide: true) { camera in
            camera = point.map { deskFocus.pick(at: $0, from: camera, width: width, height: height) }
                ?? deskFocus.release(from: camera, width: width, height: height)
        }
    }

    /// Keeps the picked machine in the middle after it has moved in the view: a turn, a new window size.
    func followDesk(to point: DeskPoint, width: Double, height: Double) {
        moveCamera(glide: true) { $0 = deskFocus.follow(to: point, from: $0, width: width, height: height) }
    }

    func moveCamera(glide: Bool, _ change: (inout DeskCamera) -> Void) {
        var next = camera
        change(&next)
        guard next != camera else { return }
        // The shorter way round: three quarters one way is one quarter the other.
        var quarters = (next.turns - camera.turns + 4) % 4
        if quarters == 3 { quarters = -1 }
        cameraGlides = glide
        camera = next
        if quarters != 0 {
            deskScene = layout.turned(camera.turns)
            refreshStage(turned: quarters)
        }
    }

    func hover(_ id: String?) {
        stage.hover(id, at: Date())
    }

    /// What has been looked over and picked is kept only for a network that names itself.
    private func loadArrivals(for network: NetworkID?) -> NewArrivals {
        guard let network, network.isStrong, let data = UserDefaults.standard.data(forKey: "arrivals." + network.value),
              let stored = try? JSONDecoder().decode(NewArrivals.self, from: data)
        else { return NewArrivals() }
        return stored
    }

    private func saveArrivals() {
        guard let network = arrivalsNetwork, network.isStrong, let data = try? JSONEncoder().encode(arrivals) else { return }
        UserDefaults.standard.set(data, forKey: "arrivals." + network.value)
    }

    #if DEBUG
    /// Development only: made-up devices instead of the network, to see the desk at any size.
    private(set) var isDemo = false

    /// Development only: what the writer said, one line a device, for the capture's text record.
    var toldLines: [String] {
        rows.compactMap { row in
            tellings[row.id].map { "told\t\(row.address)\t\($0.kind.map { "\($0)" } ?? "-")\t\($0.used)\t\($0.sentences)" }
        }
    }

    func showDemo(_ devices: [Device], lookedOver: ScanLevel? = nil, router: RouterReport? = nil, thisMac: [IPv4] = []) {
        isDemo = true
        // Made-up devices are only put into words when a writer was asked for by name.
        if writerOverride != nil { startNarrating() }
        apply(ScanSnapshot(
            state: .lookingClosely, networkID: nil, devices: devices, router: router,
            lookedOver: lookedOver, thisMac: thisMac))
    }

    /// Development only: the notes, one line each, for the capture's text record.
    var noteLines: [String] {
        notes.map { "note\t\($0.topic.rawValue)\t\($0.devices.count)\t\($0.title)\t\($0.detail)" }
    }
    #endif

    /// Starts the writer that puts devices into words: Apple's on-device model when this Mac has it,
    /// otherwise none, and the app's own wording stays.
    func startNarrating() {
        guard !narrating else { return }
        narrating = true
        let narrator = narrator
        tasks.append(Task { [weak self] in
            for await map in narrator.tellings { self?.take(map) }
        })
        useChosenWriter()
        narrate()
    }

    /// The owner picks, in Settings, who writes the descriptions. It takes effect at once.
    func choose(_ choice: WriterChoice) {
        // Choosing again what is already chosen starts it afresh: the way to wake a writer that was not answering.
        writerChoice = choice
        choice.save(to: .standard, chosenOn: place.network)
        if narrating { useChosenWriter() }
    }

    /// Where this Mac is now, as far as a model server on another machine is concerned.
    var place: WriterPlace { WriterPlace(network: networkID?.isStrong == true ? networkID?.value : nil, subnet: subnet) }

    /// True when the chosen model server is on another machine and is not used here: it was chosen on
    /// another network, or its address is not on this one.
    var serverIsElsewhere: Bool {
        guard case .server = writerChoice else { return false }
        return writerChoice.writer(appleIsReady: false, here: place, chosenOn: WriterChoice.chosenOn(in: .standard)) == nil
    }

    /// Settings has come up. Apple's model may have been switched on since launch, or the chosen server
    /// started: a writer that is new, or had stopped answering, is started; one that is working is left alone.
    func recheckWriter() {
        if narrating { useChosenWriter(.ifStopped) }
    }

    /// The writer in use, by its id, and where this Mac was when it was last worked out.
    @ObservationIgnored private var activeWriter: String?
    @ObservationIgnored private var writerPlace: WriterPlace?

    /// When to start the writer over: whenever asked; when it is another writer or had stopped answering;
    /// or only when it is another writer (news from the network must not wake one that stopped).
    private enum Restart { case always, ifStopped, ifChanged }

    private func useChosenWriter(_ restart: Restart = .always) {
        let writer: (any DeviceWriter)?
        switch writerOverride {
        case "none": writer = nil
        case "apple": writer = AppleWriter()
        default:
            writer = writerChoice.writer(
                appleIsReady: AppleModelStatus.current.isReady, here: place, chosenOn: WriterChoice.chosenOn(in: .standard))
        }
        let changed = writer?.id != activeWriter
        activeWriter = writer?.id
        writerPlace = place
        let narrator = narrator
        Task {
            switch restart {
            case .always:
                await narrator.use(writer)
            case .ifChanged:
                if changed { await narrator.use(writer) }
            case .ifStopped:
                let stopped = await narrator.isStalled
                if changed || stopped { await narrator.use(writer) }
            }
        }
    }

    private func narrate() {
        guard narrating else { return }
        let narrator = narrator
        let devices = scanned
        let first = selectedID
        let remember = networkID?.isStrong == true
        Task { await narrator.describe(devices, first: first, remember: remember) }
    }

    /// The writer has said something new. A device nothing could identify takes the writer's kind, as a guess.
    private func take(_ map: [String: Telling]) {
        guard map != tellings else { return }
        tellings = map
        let dressed = Telling.dress(scanned, with: map)
        guard dressed != devices else { return }
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .snappy(duration: 0.3)) {
            applying = true
            defer { applying = false }
            devices = dressed
            rows = DeviceRow.rows(for: dressed, at: Date())
            rebuildDesk()
        }
    }

    /// Whether what a device is shown as is the writer's guess, not something the device said or the owner chose.
    func kindIsWritersGuess(_ id: String) -> Bool {
        tellings[id]?.kind != nil && scanned.first { $0.id == id }.map { $0.kind == .unknown && $0.userKind == nil } == true
    }

    func start() {
        #if DEBUG
        guard !isDemo else { return }
        #endif
        guard !scanning else { return }
        scanning = true
        let scanner = scanner
        tasks.append(Task { [weak self] in
            for await snapshot in scanner.snapshots { self?.apply(snapshot) }
        })
        tasks.append(Task { await scanner.run(level: .listen) })
        startNarrating()
    }

    func sort(by key: SortKey) {
        if sortKey == key {
            ascending.toggle()
        } else {
            sortKey = key
            ascending = true
        }
    }

    func moveSelection(by step: Int) {
        let rows = sortedRows
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.id == selectedID }
        let next = current.map { min(max($0 + step, 0), rows.count - 1) } ?? (step > 0 ? 0 : rows.count - 1)
        selectedID = rows[next].id
    }

    func select(address: String) {
        selectedID = devices.first { $0.addresses.contains { $0.description == address } }?.id
    }

    /// Only a network that names itself can be remembered as the owner's.
    var canBeMine: Bool { networkID?.isStrong == true }

    func setMine(_ on: Bool) {
        guard let networkID, networkID.isStrong else { return }
        var all = mine
        if on { all.insert(networkID.value) } else { all.remove(networkID.value) }
        mine = all
        isMine = on
    }

    func rename(_ device: Device, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let scanner = scanner
        Task { await scanner.rename(device.id, to: trimmed.isEmpty ? nil : trimmed, kind: device.userKind, maker: device.userMaker) }
    }

    func setKind(_ device: Device, to kind: DeviceKind?) {
        let scanner = scanner
        Task { await scanner.rename(device.id, to: device.userName, kind: kind, maker: device.userMaker) }
    }

    /// The owner's word for who made a device. An empty box gives the app's own reading back.
    func setMaker(_ device: Device, to brand: String) {
        let trimmed = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        let scanner = scanner
        Task { await scanner.rename(device.id, to: device.userName, kind: device.userKind, maker: trimmed.isEmpty ? nil : trimmed) }
    }

    private var mine: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "networksMarkedAsMine") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: "networksMarkedAsMine") }
    }

    /// Keeps the network's history up to date from what the scan sees. It is remembered between launches
    /// only for a network the app can recognise again; anywhere else it lasts until the app closes.
    private func followHistory(_ snapshot: ScanSnapshot, renamed: [String: String]) {
        if snapshot.networkID != historyNetwork {
            historyNetwork = snapshot.networkID
            keeper = PresenceKeeper()
            presence = PresenceLog()
            historyLoading = false
            if let id = snapshot.networkID, id.isStrong {
                historyLoading = true
                Task { [weak self] in
                    let log = await HistoryStore.standard.load(network: id)
                    guard let self, self.historyNetwork == id else { return }
                    self.keeper = PresenceKeeper(log: log)
                    self.presence = log
                    self.historyLoading = false
                }
            }
        }
        // With no network, or no permission to look at it, there is nothing to take down.
        guard !historyLoading, snapshot.state == .listening || snapshot.state == .lookingClosely else { return }
        keeper.rekey(renamed)
        // Only a close look asks every device whether it is there, so only then does silence mean anything.
        let looking = snapshot.state == .lookingClosely && snapshot.lookedOver == .lookClosely
        guard keeper.take(snapshot.devices, looking: looking, at: Date()) || !renamed.isEmpty else { return }
        presence = keeper.log
        if let id = snapshot.networkID, id.isStrong {
            let log = keeper.log
            Task { await HistoryStore.standard.save(log, network: id) }
        }
    }

    #if DEBUG
    /// Development only: a made-up past for made-up devices, to picture the History section.
    func adoptHistory(_ made: PresenceKeeper) {
        keeper = made
        presence = made.log
        refreshNotes()
    }
    #endif

    private func apply(_ snapshot: ScanSnapshot) {
        // A device can be known by another id once more is learned about it. That only means something
        // within one stay on one network: between two named networks the same address is another device.
        let sameStay = networkID?.isStrong != true || snapshot.networkID == networkID
        let renamed = sameStay ? Rekeyed.ids(from: devices, to: snapshot.devices) : [:]
        // With Reduce Motion the list and the header change at once instead of sliding.
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .snappy(duration: 0.3)) {
            applying = true
            defer { applying = false }
            state = snapshot.state
            networkID = snapshot.networkID
            router = snapshot.router
            thisMac = Set(snapshot.thisMac)
            subnet = snapshot.subnet
            isMine = snapshot.networkID.map { $0.isStrong && mine.contains($0.value) } ?? false
            lookedClosely = snapshot.state == .lookingClosely && snapshot.lookedOver == .lookClosely
            scanned = snapshot.devices
            devices = Telling.dress(scanned, with: tellings)
            rows = DeviceRow.rows(for: devices, at: Date())
            if snapshot.networkID != arrivalsNetwork {
                arrivalsNetwork = snapshot.networkID
                arrivals = loadArrivals(for: snapshot.networkID)
                filter = nil
                makersFound = nil
            }
            let before = arrivals
            // A re-keyed device keeps its machine, stays picked, and stays off the New tray if it was taken off it.
            arrivals.follow(renamed)
            if let level = snapshot.lookedOver { arrivals.settle(level, at: Date()) }
            if !devices.isEmpty { arrivals.prune(to: Set(devices.map(\.id))) }
            if arrivals != before { saveArrivals() }
            if let id = selectedID, !devices.contains(where: { $0.id == id }) { selectedID = renamed[id] }
            self.renamed = renamed
            followHistory(snapshot, renamed: renamed)
            rebuildDesk()
            hasPicture = true
        }
        // A model server on another machine belongs to the network it was chosen on: moving on or off
        // that network switches it off or on. A writer that is working is left alone.
        if narrating, place != writerPlace { useChosenWriter(.ifChanged) }
        narrate()
        guard let id = snapshot.networkID else { return }
        // The app always looks closely, on every network (owner's decision). The scanner only listens for
        // the first moments, until it knows which network it is on.
        if snapshot.state == .listening {
            let scanner = scanner
            Task { await scanner.setLevel(.lookClosely, on: id) }
        }
    }
}
