/// Everything the scanner can look through. The live set talks to the network; tests swap in fakes.
public struct Sources: Sendable {
    public var subnet: @Sendable () -> Subnet?
    public var access: any AccessChecking
    public var neighbours: any NeighbourReading
    public var pinger: any Pinging
    public var browser: any ServiceBrowsing
    public var upnp: any UPnPDiscovering
    public var ports: any PortChecking
    public var web: any WebReading
    public var greetings: any GreetingReading
    public var router: any RouterAsking
    public var routerNames: any RouterNaming

    public init(
        subnet: @escaping @Sendable () -> Subnet?, access: any AccessChecking, neighbours: any NeighbourReading,
        pinger: any Pinging, browser: any ServiceBrowsing, upnp: any UPnPDiscovering, ports: any PortChecking,
        web: any WebReading, greetings: any GreetingReading, router: any RouterAsking, routerNames: any RouterNaming
    ) {
        self.subnet = subnet
        self.access = access
        self.neighbours = neighbours
        self.pinger = pinger
        self.browser = browser
        self.upnp = upnp
        self.ports = ports
        self.web = web
        self.greetings = greetings
        self.router = router
        self.routerNames = routerNames
    }

    public static let live = Sources(
        subnet: { Subnet.current() }, access: LiveAccessCheck(), neighbours: LiveNeighbours(), pinger: LivePinger(),
        browser: LiveServiceBrowser(), upnp: LiveUPnPClient(), ports: LivePortChecker(), web: LiveWebReader(),
        greetings: LiveGreetingReader(), router: LiveRouterClient(), routerNames: LiveRouterNames())
}
