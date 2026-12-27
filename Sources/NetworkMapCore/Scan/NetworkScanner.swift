import Foundation

/// Keeps the picture of the network current. One pass hears what the network announces, checks
/// which known devices still answer and, unless the owner asked it to only listen here, looks closely.
/// Everything it sends goes through `Sources`, and nothing is sent to an address outside the subnet.
public actor NetworkScanner {
    public struct Timing: Sendable {
        /// How often each known device is checked for a response.
        public var liveness: Duration = .seconds(45)
        /// How soon to look again when there is nothing to see: macOS has not allowed the app yet, or the Mac
        /// is on no network. The owner is often fixing exactly that, with the window in front of them.
        public var waiting: Duration = .seconds(2)
        /// How often the subnet is swept and devices are looked at closely.
        public var fullSweep: Duration = .seconds(300)
        public var pingTimeout: Duration = .seconds(1)
        public var portTimeout: Duration = .milliseconds(400)
        public var upnpWait: Duration = .seconds(3)
        /// The least time between two looks at where the Mac is while a pass is under way. Each look
        /// asks the system for its routes, which is too costly to do before every handful of pings.
        public var placeCheck: Duration = .seconds(2)
        public var sleep: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }

        public init() {}
    }

    public static let ports = [
        21, 22, 23, 53, 80, 443, 445, 548, 554, 631, 1883, 5000, 5001, 6668, 7000, 7100, 8008, 8009, 8080, 8443,
        8554, 8883, 8888, 9000, 9999, 10001, 49152, 49153, 62078,
    ]
    static let webPorts: Set<Int> = [80, 8080, 8008, 8888, 5000, 9000, 49152, 49153]
    static let secureWebPorts: Set<Int> = [443, 8443]
    static let greetingPorts: Set<Int> = [21, 22, 23]

    public nonisolated let snapshots: AsyncStream<ScanSnapshot>
    private let continuation: AsyncStream<ScanSnapshot>.Continuation
    private let sources: Sources
    private let registry: MakerRegistry
    private let store: (any InventoryStoring)?
    private let now: @Sendable () -> Date
    private let timing: Timing

    private var level: ScanLevel = .listen
    private var stopped = false
    private var rerun = false
    private var merger: DeviceMerger
    private var subnet: Subnet?
    private var state: ScanState = .noNetwork
    private var networkID: NetworkID?
    private var routerReport: RouterReport?
    private var gateway: UPnPDevice?
    private var announced: Set<IPv4> = []
    private var lastSweep: Date?
    private var lookedAt: [IPv4: Date] = [:]
    private var namedAt: [IPv4: Date] = [:]
    private var browserTask: Task<Void, Never>?
    private var napTask: Task<Void, Never>?
    private var lastEmitted: ScanSnapshot?
    /// The one network a close look is allowed on: the one the Mac was on when it was asked for.
    private var approved: NetworkID?
    private var approvalPending = false
    /// Whether this pass saw the network name itself again.
    private var confirmed = false
    private var unconfirmed = 0
    private var lastPassEnded: Date?
    /// The network a close look has actually run on since the Mac got here.
    private var lookedCloselyAt: NetworkID?
    /// The deepest level at which a whole pass has finished since the Mac got here.
    private var lookedOver: ScanLevel?
    /// When this pass last checked that the Mac is still where the pass began.
    private var lastStep: Date?
    /// When this pass last asked the system where the Mac is.
    private var lastPlaceRead: Date?
    /// Set once a pass finds the Mac moved or slept in the middle of it.
    private var broken = false
    /// Passes given up in a row, so a pass that can never finish is not retried without a pause.
    private var abandoned = 0
    private var listener = 0
    /// Every name the router has given for itself during this stay. Some routers serve more than one
    /// gateway description, and not every one answers every search.
    private var routerIdentifiers: Set<String> = []

    public init(
        sources: Sources, registry: MakerRegistry, store: (any InventoryStoring)?,
        now: @escaping @Sendable () -> Date = { Date() }, timing: Timing = Timing()
    ) {
        self.sources = sources
        self.registry = registry
        self.store = store
        self.now = now
        self.timing = timing
        merger = DeviceMerger(registry: registry)
        (snapshots, continuation) = AsyncStream.makeStream(of: ScanSnapshot.self, bufferingPolicy: .bufferingNewest(1))
    }

    /// The latest picture.
    public var current: ScanSnapshot {
        lastEmitted ?? ScanSnapshot(state: .noNetwork, networkID: nil, devices: [], router: nil)
    }

    /// Scans until `stop()` is called or the task is cancelled.
    public func run(level: ScanLevel) async {
        setLevel(level)
        stopped = false
        while !stopped, !Task.isCancelled {
            await cycle()
            if stopped { break }
            await nap()
        }
        stopListening()
    }

    /// - Parameter network: the network the user was looking at when they asked for a close look.
    ///   The window can show the previous network for a moment after the Mac moves; a close look
    ///   asked for in that moment is for neither network.
    public func setLevel(_ level: ScanLevel, on network: NetworkID? = nil) {
        if level == .lookClosely, let network, network != networkID { return }
        guard level != self.level else { return }
        self.level = level
        // A close look is for the network the Mac is on now, and for no other.
        approved = level == .lookClosely ? networkID : nil
        approvalPending = level == .lookClosely && networkID == nil
        if level == .listen { lookedCloselyAt = nil }
        lastSweep = nil
        lookedAt = [:]
        rerun = true
        napTask?.cancel()
    }

    public func stop() {
        stopped = true
        napTask?.cancel()
        stopListening()
    }

    /// Records what the owner says about a device: its name, what it is, and who made it.
    public func rename(_ id: String, to name: String?, kind: DeviceKind?, maker: String?) async {
        merger.rename(id, to: name, kind: kind, maker: maker)
        emit()
        if let network = storable { await store?.rename(id, to: name, kind: kind, maker: maker, network: network) }
    }

    public func forget(_ id: String) async {
        merger.forget(id)
        emit()
        if let network = storable { await store?.forget(id, network: network) }
    }

    // MARK: One pass

    func cycle() async {
        repeat {
            rerun = false
            await pass()
        } while rerun && !stopped
    }

    private func pass() async {
        defer { lastPassEnded = now() }
        broken = false
        guard let subnet = sources.subnet() else {
            startOver()
            self.subnet = nil
            state = .noNetwork
            stopListening()
            emit()
            return
        }
        guard await sources.access.localNetworkAllowed() else {
            state = .blocked
            emit()
            return
        }
        if let previous = self.subnet {
            // After a long sleep, or at a different address, the Mac may be on another network numbered
            // the same way. Nothing from before is trusted then: not the devices, not the network's name,
            // not the level asked for there.
            let slept = lastPassEnded.map { now().timeIntervalSince($0) > Self.longGap(timing) } ?? false
            if slept || !Self.sameNetwork(previous, subnet) || previous.own != subnet.own { startOver() }
        }
        self.subnet = subnet
        merger.ownAddresses = Set([subnet.own] + subnet.others)
        lastStep = now()
        lastPlaceRead = lastStep
        state = .listening
        listen()
        emit()

        // What the network announces.
        let entries = ((try? await sources.neighbours.read()) ?? []).filter {
            $0.hardwareAddress != nil && subnet.contains($0.address)
        }
        let found = await sources.upnp.discover(timeout: timing.upnpWait).filter { subnet.contains($0.address) }
        // Discovery waits on every device that answers, however slow, so only the Mac's place is checked after it.
        lastStep = now()
        guard stillThere() else { return abandon() }
        for entry in entries {
            announced.insert(entry.address)
            merger.merge(.neighbour(entry), at: now())
        }
        for device in found {
            announced.insert(device.address)
            merger.merge(.upnp(device), at: now())
        }
        guard await settleNetworkID(subnet, found: found, neighbours: entries) else {
            // This is a different network: forget the old one and look again from nothing.
            startOver()
            rerun = true
            emit()
            return
        }
        if level == .lookClosely, approved != networkID {
            level = .listen
            approved = nil
        }
        emit()
        // A network that names itself and did not this time may not be the one the Mac was on. Nothing
        // more is sent until it does.
        guard confirmed else { return }
        let closely = level == .lookClosely
        if closely { lookedCloselyAt = networkID }
        emit()

        // Who is still there.
        let sweeping = closely && isDue(lastSweep)
        var targets = Set(closely ? merger.addresses : Array(announced)).filter(subnet.contains)
        if sweeping {
            targets.formUnion(subnet.sweepAddresses())
            targets.insert(subnet.own)
            lastSweep = now()
        }
        await ping(targets.sorted())
        guard stillThere() else { return abandon() }
        emit()

        await askRouterForNames(subnet, closely: closely)
        guard stillThere() else { return abandon() }
        emit()

        if closely {
            if sweeping, let gateway {
                let report = await sources.router.report(from: gateway)
                // A router can take minutes to read out a long list. That wait is not the Mac sleeping, so
                // only its place is checked after it.
                lastStep = now()
                guard stillThere() else { return abandon() }
                if let report {
                    routerReport = report
                    emit()
                }
            }
            let due = merger.devices.compactMap { device -> IPv4? in
                guard device.lastReplyMs != nil, let address = device.addresses.first(where: subnet.contains) else { return nil }
                return isDue(lookedAt[address]) ? address : nil
            }
            await lookClosely(at: due)
            guard stillThere() else { return abandon() }
        }

        if let network = storable { await store?.save(merger.devices, network: network) }
        abandoned = 0
        // Only a close look that swept the whole network has seen everything a close look can.
        if sweeping {
            lookedOver = .lookClosely
        } else if lookedOver == nil {
            lookedOver = .listen
        }
        emit()
    }

    /// False once the Mac is no longer where this pass began: on another network, at another address,
    /// or back from a sleep long enough to have been carried somewhere else.
    private func stillThere() -> Bool {
        guard !broken, let began = subnet else { return false }
        let moment = now()
        let gap = moment.timeIntervalSince(lastStep ?? moment)
        lastStep = moment
        guard gap <= Self.longGap(timing) else {
            broken = true
            return false
        }
        if let last = lastPlaceRead, moment.timeIntervalSince(last) < Self.seconds(timing.placeCheck) { return true }
        lastPlaceRead = moment
        guard let current = sources.subnet(), Self.sameNetwork(began, current), began.own == current.own else {
            broken = true
            return false
        }
        return true
    }

    /// The Mac moved or slept in the middle of a pass. What the pass found may belong to two networks,
    /// so none of it is kept or saved.
    private func abandon() {
        startOver()
        abandoned += 1
        rerun = abandoned < 2
        emit()
    }

    /// Takes in one service heard by the Bonjour listener. `from` names the listener that heard it.
    func absorb(_ record: ServiceRecord, from heardBy: Int? = nil) {
        if let heardBy, heardBy != listener { return }
        guard let subnet, state == .listening || state == .lookingClosely else { return }
        let addresses = record.addresses.filter(subnet.contains)
        guard !addresses.isEmpty else { return }
        announced.formUnion(addresses)
        merger.merge(.service(record, addresses: addresses), at: now())
        emit()
    }

    /// Takes in hardware addresses from a read of this Mac's own table that the owner approved with an
    /// admin password. Only devices already shown, on a network being looked at closely, are touched, and
    /// the read is used this once: an address can pass to another device later. The network keeps its
    /// name. Returns how many devices gained a maker.
    @discardableResult
    public func absorb(neighbours entries: [NeighbourEntry]) -> Int {
        guard let subnet, level == .lookClosely, state == .listening || state == .lookingClosely else { return 0 }
        var gained = 0
        for entry in entries where entry.hardwareAddress != nil && subnet.contains(entry.address) {
            guard let before = merger.device(at: entry.address) else { continue }
            merger.merge(.neighbour(entry), at: now())
            if before.maker == nil, merger.device(at: entry.address)?.maker != nil { gained += 1 }
        }
        emit()
        return gained
    }

    // MARK: Steps

    private func ping(_ targets: [IPv4]) async {
        let pinger = sources.pinger
        let timeout = timing.pingTimeout
        var index = 0
        while index < targets.count, !stopped, stillThere() {
            let batch = Array(targets[index..<min(index + 32, targets.count)])
            index += 32
            let replies = await withTaskGroup(of: (IPv4, Duration?).self) { group in
                for address in batch {
                    group.addTask {
                        // A second try: the first packet to a sleepy device is often lost.
                        if let reply = await pinger.ping(address, timeout: timeout) { return (address, reply) }
                        return (address, await pinger.ping(address, timeout: timeout))
                    }
                }
                var all: [(IPv4, Duration?)] = []
                for await reply in group { all.append(reply) }
                return all
            }
            // Replies that came in after the Mac moved are from somewhere else.
            guard stillThere() else { return }
            for (address, reply) in replies {
                merger.merge(.ping(address, milliseconds: reply.map(Self.milliseconds)), at: now())
            }
        }
    }

    private func askRouterForNames(_ subnet: Subnet, closely: Bool) async {
        guard let router = subnet.router else { return }
        let candidates = closely
            ? merger.devices.filter { $0.lastReplyMs != nil }.flatMap(\.addresses)
            : announced.sorted()
        let due = candidates.filter { subnet.contains($0) && isDue(namedAt[$0]) }
        let names = sources.routerNames
        var index = 0
        while index < due.count, !stopped, stillThere() {
            let batch = Array(due[index..<min(index + 8, due.count)])
            index += 8
            let found = await withTaskGroup(of: (IPv4, String?).self) { group in
                for address in batch {
                    group.addTask { (address, await names.name(of: address, askingRouter: router)) }
                }
                var all: [(IPv4, String?)] = []
                for await item in group { all.append(item) }
                return all
            }
            guard stillThere() else { return }
            for (address, name) in found {
                namedAt[address] = now()
                if let name { merger.merge(.routerName(address, name), at: now()) }
            }
        }
    }

    private struct CloseLook: Sendable {
        let address: IPv4
        let open: [Int]
        let pages: [WebHead]
        let greetings: [Greeting]
    }

    private func lookClosely(at addresses: [IPv4]) async {
        let sources = sources
        let timeout = timing.portTimeout
        var index = 0
        while index < addresses.count, !stopped, level == .lookClosely, stillThere() {
            let batch = Array(addresses[index..<min(index + 6, addresses.count)])
            index += 6
            let looks = await withTaskGroup(of: CloseLook.self) { group in
                for address in batch {
                    group.addTask { await Self.look(at: address, sources: sources, timeout: timeout) }
                }
                var all: [CloseLook] = []
                for await look in group { all.append(look) }
                return all
            }
            guard stillThere() else { return }
            for look in looks {
                lookedAt[look.address] = now()
                merger.merge(.ports(look.address, look.open), at: now())
                merger.merge(.web(look.address, look.pages), at: now())
                merger.merge(.greetings(look.address, look.greetings), at: now())
            }
            emit()
        }
    }

    /// One device, one connection at a time: ports, then front pages, then greetings.
    private static func look(at address: IPv4, sources: Sources, timeout: Duration) async -> CloseLook {
        let open = await sources.ports.openPorts(on: address, among: ports, timeout: timeout)
        var pages: [WebHead] = []
        for port in open where webPorts.contains(port) || secureWebPorts.contains(port) {
            if let page = await sources.web.head(of: address, port: port, secure: secureWebPorts.contains(port)) {
                pages.append(page)
            }
        }
        var greetings: [Greeting] = []
        for port in open where greetingPorts.contains(port) {
            if let text = await sources.greetings.greeting(from: address, port: port) {
                greetings.append(Greeting(port: port, text: text))
            }
        }
        return CloseLook(address: address, open: open, pages: pages, greetings: greetings)
    }

    // MARK: The network's identity

    /// Works out which network this is and whether it named itself in this pass. False means the Mac
    /// is on a different network than before: the router now gives another name, or the network has
    /// gone three passes without giving the one it had.
    ///
    /// Only the router can name the network: an internet gateway description served from the router's
    /// own address, or the router's hardware address. Anything else on the network could claim to be
    /// a network the owner has said something about (only listen here, this one is mine).
    private func settleNetworkID(_ subnet: Subnet, found: [UPnPDevice], neighbours: [NeighbourEntry]) async -> Bool {
        let atRouter = found.filter { device in
            device.address == subnet.router && device.description?.deviceType?.contains("InternetGatewayDevice") == true
        }
        if let any = atRouter.first { gateway = any }
        let named = atRouter.filter { !($0.description?.udn ?? "").isEmpty }
            .sorted { ($0.description?.udn ?? "") < ($1.description?.udn ?? "") }
        let hardware = subnet.router.flatMap { router in neighbours.first { $0.address == router }?.hardwareAddress }

        if let current = networkID, current.isStrong {
            // A name once given stands until the router contradicts it. A pass in which the router says
            // nothing is a pass without a name, not a new network.
            let again: Bool
            let contradicted: Bool
            if current.value.hasPrefix("upnp:") {
                let given = Set(named.compactMap { $0.description?.udn })
                if let match = named.first(where: { "upnp:" + ($0.description?.udn ?? "") == current.value }) { gateway = match }
                again = !given.isDisjoint(with: routerIdentifiers)
                contradicted = !given.isEmpty && !again
                if again { routerIdentifiers.formUnion(given) }
            } else {
                again = hardware.map { "router:" + $0.description == current.value } ?? false
                contradicted = hardware != nil && !again
            }
            if contradicted { return false }
            confirmed = again
            unconfirmed = again ? 0 : unconfirmed + 1
            return unconfirmed < 3
        }

        let hostBits = UInt32(32 - min(max(subnet.prefixLength, 0), 32))
        let base = IPv4(value: hostBits >= 32 ? 0 : subnet.own.value & ~((UInt32(1) << hostBits) - 1))
        var candidate = NetworkID(value: "gateway:\(subnet.router ?? base)/\(subnet.prefixLength)", isStrong: false)
        if let first = named.first, let identifier = first.description?.udn {
            candidate = NetworkID(value: "upnp:" + identifier, isStrong: true)
            gateway = first
            routerIdentifiers = Set(named.compactMap { $0.description?.udn })
        } else if let hardware {
            candidate = NetworkID(value: "router:" + hardware.description, isStrong: true)
        }
        // A network with no name of its own has nothing to check: it is trusted while the Mac stays put.
        confirmed = true
        unconfirmed = 0
        if networkID == candidate { return true }
        // What is remembered of a network is read before the network is named, so that no picture ever
        // shows the name without it. Services heard meanwhile are still shown, under the old name.
        var remembered: [Device] = []
        if candidate.isStrong, let store { remembered = await store.load(network: candidate) }
        // The same network, which has now named itself.
        if let current = networkID, approved == current { approved = candidate }
        networkID = candidate
        if approvalPending {
            approved = candidate
            approvalPending = false
        }
        for device in remembered { merger.merge(.remembered(device), at: now()) }
        return true
    }

    private var storable: NetworkID? { networkID?.isStrong == true ? networkID : nil }

    // MARK: Housekeeping

    private func listen() {
        guard browserTask == nil else { return }
        listener += 1
        let number = listener
        let stream = sources.browser.records()
        browserTask = Task { [weak self] in
            for await record in stream { await self?.absorb(record, from: number) }
            await self?.listenerEnded(number)
        }
    }

    /// Only the listener in use may clear the slot; one that was replaced ends later than its successor starts.
    private func listenerEnded(_ number: Int) {
        if number == listener { browserTask = nil }
    }

    private func stopListening() {
        browserTask?.cancel()
        browserTask = nil
    }

    private func nap() async {
        let sleep = timing.sleep
        let duration = state == .blocked || state == .noNetwork ? timing.waiting : timing.liveness
        let task = Task { await sleep(duration) }
        napTask = task
        await task.value
        napTask = nil
    }

    private func startOver() {
        // The listener reports a service once and then only when it changes, so it has to start again too.
        stopListening()
        merger = DeviceMerger(registry: registry)
        lookedCloselyAt = nil
        lookedOver = nil
        level = .listen
        approved = nil
        approvalPending = false
        confirmed = false
        unconfirmed = 0
        lastPassEnded = nil
        networkID = nil
        routerReport = nil
        gateway = nil
        routerIdentifiers = []
        announced = []
        lastSweep = nil
        lookedAt = [:]
        namedAt = [:]
    }

    private func emit() {
        let hidden = state == .noNetwork || state == .blocked
        let snapshot = ScanSnapshot(
            state: hidden ? state : (level == .lookClosely ? .lookingClosely : .listening), networkID: hidden ? nil : networkID,
            devices: hidden ? [] : merger.devices, router: hidden ? nil : routerReport,
            lookedCloselyAt: hidden ? nil : lookedCloselyAt, lookedOver: hidden ? nil : lookedOver,
            thisMac: hidden ? [] : (subnet.map { [$0.own] + $0.others } ?? []), subnet: hidden ? nil : subnet)
        guard snapshot != lastEmitted else { return }
        lastEmitted = snapshot
        continuation.yield(snapshot)
    }

    private func isDue(_ last: Date?) -> Bool {
        guard let last else { return true }
        return now().timeIntervalSince(last) >= Self.seconds(timing.fullSweep)
    }

    private static func sameNetwork(_ left: Subnet, _ right: Subnet) -> Bool {
        left.router == right.router && left.prefixLength == right.prefixLength && left.contains(right.own)
    }

    /// Longer than this between two checks means the Mac was asleep, and may have been carried elsewhere.
    private static func longGap(_ timing: Timing) -> Double { seconds(timing.liveness) * 3 }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    private static func milliseconds(_ duration: Duration) -> Double { seconds(duration) * 1000 }
}
