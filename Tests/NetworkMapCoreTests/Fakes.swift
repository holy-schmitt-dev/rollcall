import Foundation
@testable import NetworkMapCore

/// `ip(".20")` is 192.168.1.20.
func ip(_ last: String) -> IPv4 { IPv4("192.168.1" + last)! }

/// Notices when two connections to one device are open at the same time.
final class ConnectionLog: @unchecked Sendable {
    private let lock = NSLock()
    private var open: Set<IPv4> = []
    private var overlapped = false

    var sawOverlap: Bool { lock.withLock { overlapped } }

    func during(_ address: IPv4) async {
        lock.withLock { if !open.insert(address).inserted { overlapped = true } }
        try? await Task.sleep(for: .milliseconds(2))
        lock.withLock { _ = open.remove(address) }
    }
}

/// A thread-safe list of what a fake was asked.
final class CallLog<Item: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Item] = []

    var all: [Item] { lock.withLock { items } }
    var count: Int { lock.withLock { items.count } }
    @discardableResult func add(_ item: Item) -> Int { lock.withLock { items.append(item); return items.count } }
    func reset() { lock.withLock { items = [] } }
}

final class FakeAccess: AccessChecking, @unchecked Sendable {
    var allowed = true
    let calls = CallLog<Bool>()
    func localNetworkAllowed() async -> Bool { calls.add(allowed); return allowed }
}

final class FakeNeighbours: NeighbourReading, @unchecked Sendable {
    var entries: [NeighbourEntry] = []
    let calls = CallLog<Bool>()
    func read() async throws -> [NeighbourEntry] { calls.add(true); return entries }
}

final class FakePinger: Pinging, @unchecked Sendable {
    var replies: [IPv4: Double] = [:]
    let asked = CallLog<IPv4>()
    func ping(_ address: IPv4, timeout: Duration) async -> Duration? {
        asked.add(address)
        return replies[address].map { .milliseconds($0) }
    }
}

final class FakeBrowser: ServiceBrowsing, @unchecked Sendable {
    var toYield: [ServiceRecord] = []
    /// The real listener's stream stays open until its consumer stops.
    var keepOpen = false
    let starts = CallLog<Bool>()
    func records() -> AsyncStream<ServiceRecord> {
        starts.add(true)
        let items = toYield
        let keepOpen = keepOpen
        return AsyncStream { continuation in
            for item in items { continuation.yield(item) }
            if !keepOpen { continuation.finish() }
        }
    }
}

final class FakeUPnP: UPnPDiscovering, @unchecked Sendable {
    var devices: [UPnPDevice] = []
    let calls = CallLog<Bool>()
    func discover(timeout: Duration) async -> [UPnPDevice] { calls.add(true); return devices }
}

final class FakePorts: PortChecking, @unchecked Sendable {
    var open: [IPv4: [Int]] = [:]
    let calls = CallLog<IPv4>()
    let log: ConnectionLog
    /// Called with the number of checks begun so far, so a test can change the world in the middle of a pass.
    var onCall: (@Sendable (Int) -> Void)?
    init(log: ConnectionLog) { self.log = log }
    func openPorts(on address: IPv4, among ports: [Int], timeout: Duration) async -> [Int] {
        let count = calls.add(address)
        onCall?(count)
        await log.during(address)
        return (open[address] ?? []).filter(ports.contains)
    }
}

final class FakeWeb: WebReading, @unchecked Sendable {
    var page: WebHead? = WebHead(status: 200, server: "test/1.0", title: "Front page", redirect: nil)
    let calls = CallLog<String>()
    let log: ConnectionLog
    init(log: ConnectionLog) { self.log = log }
    func head(of address: IPv4, port: Int, secure: Bool) async -> WebHead? {
        calls.add("\(address):\(port):\(secure)")
        await log.during(address)
        return page
    }
}

final class FakeGreetings: GreetingReading, @unchecked Sendable {
    var text: String? = "SSH-2.0-Test_1.0"
    let calls = CallLog<String>()
    let log: ConnectionLog
    init(log: ConnectionLog) { self.log = log }
    func greeting(from address: IPv4, port: Int) async -> String? {
        calls.add("\(address):\(port)")
        await log.during(address)
        return text
    }
}

final class FakeRouter: RouterAsking, @unchecked Sendable {
    var result: RouterReport?
    /// Called while the router is "answering", so a test can let time pass.
    var onAsk: (@Sendable () -> Void)?
    let calls = CallLog<IPv4>()
    func report(from device: UPnPDevice) async -> RouterReport? {
        calls.add(device.address)
        onAsk?()
        return result
    }
}

final class FakeRouterNames: RouterNaming, @unchecked Sendable {
    var names: [IPv4: String] = [:]
    let asked = CallLog<IPv4>()
    let routers = CallLog<IPv4>()
    func name(of address: IPv4, askingRouter router: IPv4) async -> String? {
        asked.add(address)
        routers.add(router)
        return names[address]
    }
}

final class FakeStore: InventoryStoring, @unchecked Sendable {
    var stored: [String: [Device]] = [:]
    let loads = CallLog<String>()
    let saves = CallLog<(network: String, devices: [Device])>()
    let renames = CallLog<String>()
    let brands = CallLog<String>()
    let forgets = CallLog<String>()
    /// Runs while the saved inventory is being read, as other work can on the real scanner.
    var onLoad: (@Sendable () async -> Void)?
    func load(network: NetworkID) async -> [Device] {
        loads.add(network.value)
        await onLoad?()
        return stored[network.value] ?? []
    }
    func save(_ devices: [Device], network: NetworkID) async { saves.add((network.value, devices)) }
    func rename(_ id: String, to name: String?, kind: DeviceKind?, maker: String?, network: NetworkID) async {
        renames.add("\(id)|\(name ?? "-")")
        brands.add("\(id)|\(maker ?? "-")")
    }
    func forget(_ id: String, network: NetworkID) async { forgets.add(id) }
}

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Date { lock.withLock { date } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date += seconds } }
}

final class Box<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
}

final class ScannerBox: @unchecked Sendable {
    var scanner: NetworkScanner?
}

func gateway(_ last: String = ".1", identifier: String? = "uuid:router-1") -> UPnPDevice {
    let xml = """
        <root><device><deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:2</deviceType>
        <friendlyName>Router</friendlyName><manufacturer>Linksys</manufacturer>\(identifier.map { "<UDN>\($0)</UDN>" } ?? "")
        <serviceList><service><serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>
        <controlURL>/ctl</controlURL></service></serviceList></device></root>
        """
    let reply = SSDPReply(location: URL(string: "http://192.168.1\(last):49152/desc.xml"), server: "Linux UPnP/1.0", searchTarget: "upnp:rootdevice", usn: nil)
    return UPnPDevice(address: ip(last), reply: reply, description: UPnPDescription.parse(Data(xml.utf8)))
}

/// A UPnP device that is not an internet gateway, such as the second description many routers serve.
func described(
    _ last: String, type: String = "urn:schemas-wifialliance-org:device:WFADevice:1", identifier: String?,
    name: String = "WPS Access Point", port: Int = 49153
) -> UPnPDevice {
    let xml = """
        <root><device><deviceType>\(type)</deviceType><friendlyName>\(name)</friendlyName>
        <manufacturer>Linksys</manufacturer>\(identifier.map { "<UDN>\($0)</UDN>" } ?? "")</device></root>
        """
    let reply = SSDPReply(location: URL(string: "http://192.168.1\(last):\(port)/desc.xml"), server: "Linux UPnP/1.0", searchTarget: "upnp:rootdevice", usn: nil)
    return UPnPDevice(address: ip(last), reply: reply, description: UPnPDescription.parse(Data(xml.utf8)))
}

func announcement(_ name: String, type: String = "_airplay._tcp", host: String, at addresses: [IPv4], text: [String: String] = [:]) -> ServiceRecord {
    ServiceRecord(name: name, type: type, host: host, addresses: addresses, port: 7000, text: text)
}

/// Every fake a scanner needs, and a scanner wired to them.
struct Kit {
    let log = ConnectionLog()
    let access = FakeAccess()
    let neighbours = FakeNeighbours()
    let pinger = FakePinger()
    let browser = FakeBrowser()
    let upnp = FakeUPnP()
    let ports: FakePorts
    let web: FakeWeb
    let greetings: FakeGreetings
    let router = FakeRouter()
    let names = FakeRouterNames()
    let store = FakeStore()
    let clock = TestClock()
    let network = Box<Subnet?>(Subnet(own: ip(".200"), router: ip(".1"), prefixLength: 24))
    /// How many times the scanner asked where the Mac is. The real answer costs a system call.
    let placeReads = CallLog<Bool>()
    var subnet: Subnet? {
        get { network.value }
        nonmutating set { network.value = newValue }
    }

    init() {
        ports = FakePorts(log: log)
        web = FakeWeb(log: log)
        greetings = FakeGreetings(log: log)
    }

    static var noWaiting: NetworkScanner.Timing {
        var timing = NetworkScanner.Timing()
        timing.sleep = { _ in }
        // The test clock stands still during a pass, so tests check the Mac's place at every step.
        timing.placeCheck = .zero
        return timing
    }

    func scanner(storing: Bool = false, timing: NetworkScanner.Timing = Kit.noWaiting) -> NetworkScanner {
        let network = network
        let clock = clock
        let placeReads = placeReads
        let sources = Sources(
            subnet: { placeReads.add(true); return network.value }, access: access, neighbours: neighbours, pinger: pinger, browser: browser, upnp: upnp,
            ports: ports, web: web, greetings: greetings, router: router, routerNames: names)
        return NetworkScanner(
            sources: sources, registry: MakerRegistry(makers: "d0:3f:27\tWyze Labs Inc\n", names: "wyze labs\tWyze\n"),
            store: storing ? store : nil, now: { clock.now }, timing: timing)
    }
}
