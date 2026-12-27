/// How far the app may go on the current network.
public enum ScanLevel: Sendable {
    /// Only what ordinary apps do: hear announcements and check the devices that announced themselves.
    case listen
    /// Also sweep the subnet, check common ports and read front pages. The app always works at this level,
    /// on every network (owner's decision); it only listens for the first moments on a network.
    case lookClosely
}

public enum ScanState: Sendable, Equatable {
    case noNetwork, blocked, listening, lookingClosely
}

/// Names the network the Mac is on, so its inventory and what the owner said about it can be remembered.
public struct NetworkID: Hashable, Sendable, Codable {
    public let value: String
    /// Strong identities come from the router itself. A weak one (gateway address and size) is shared by many networks.
    public let isStrong: Bool

    public init(value: String, isStrong: Bool) {
        self.value = value
        self.isStrong = isStrong
    }
}

/// The picture of the network at one moment.
public struct ScanSnapshot: Sendable, Equatable {
    public let state: ScanState
    public let networkID: NetworkID?
    public let devices: [Device]
    public let router: RouterReport?
    /// The network a close look has actually run on during this stay. It is set only after the network
    /// named itself.
    public let lookedCloselyAt: NetworkID?
    /// The deepest level at which a whole pass has finished during this stay. Until then the devices
    /// turning up were there all along; after it, one that turns up is an arrival.
    public let lookedOver: ScanLevel?
    /// Every address this Mac has on the network, the one in use first.
    public let thisMac: [IPv4]
    /// The network this Mac is on: its own address there and how far the network reaches.
    public let subnet: Subnet?

    public init(
        state: ScanState, networkID: NetworkID?, devices: [Device], router: RouterReport?, lookedCloselyAt: NetworkID? = nil,
        lookedOver: ScanLevel? = nil, thisMac: [IPv4] = [], subnet: Subnet? = nil
    ) {
        self.thisMac = thisMac
        self.subnet = subnet
        self.state = state
        self.networkID = networkID
        self.devices = devices
        self.router = router
        self.lookedCloselyAt = lookedCloselyAt
        self.lookedOver = lookedOver
    }
}

public protocol InventoryStoring: Sendable {
    func load(network: NetworkID) async -> [Device]
    func save(_ devices: [Device], network: NetworkID) async
    func rename(_ id: String, to name: String?, kind: DeviceKind?, maker: String?, network: NetworkID) async
    func forget(_ id: String, network: NetworkID) async
}
