import Foundation

/// One line of the device list, already worded for display.
public struct DeviceRow: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let brand: String
    public let address: String
    public let answersIn: String
    public let says: String
    public let isAnswering: Bool
    /// Nothing heard from it for half an hour: it is no longer here.
    public let isAway: Bool
    public let kind: DeviceKind
    /// Sort keys: the address as a number, and the reply time with silent devices last.
    /// For a device that is away, `answersIn` is how long it has been gone ("3 days").
    public let addressOrder: UInt32
    public let replyOrder: Double

    /// `now` says when the row is made, so it can tell who is away; without it nobody is.
    public init(_ device: Device, at now: Date? = nil) {
        let lowest = device.addresses.min()
        let away = now.map { device.isAway(at: $0) } ?? false
        id = device.id
        name = device.displayName
        brand = device.maker ?? "Unknown"
        address = lowest?.description ?? "Not connected"
        // One that is away shows how long it has been gone where the others show how fast they answer.
        let gone = now.flatMap { away ? $0.timeIntervalSince(device.lastSeen) : nil }
        answersIn = gone.map(Spans.words) ?? Self.answersIn(device.lastReplyMs)
        says = device.says.rawValue
        isAnswering = device.lastReplyMs != nil
        isAway = away
        kind = device.effectiveKind
        addressOrder = lowest?.value ?? .max
        // Those away sort after every reply time, the one gone the shortest time first.
        replyOrder = gone.map { 1e12 + $0 } ?? device.lastReplyMs ?? .infinity
    }

    /// The devices still on the desk, lowest address first.
    public static func rows(for devices: [Device], at now: Date) -> [DeviceRow] {
        devices.filter { $0.onDesk(at: now) }.map { DeviceRow($0, at: now) }
            .sorted { ($0.addressOrder, $0.id) < ($1.addressOrder, $1.id) }
    }

    static func answersIn(_ milliseconds: Double?) -> String {
        guard let milliseconds else { return "No reply" }
        return milliseconds < 1 ? "Under 1 ms" : "\(Int(milliseconds.rounded())) ms"
    }
}

extension Device {
    /// Away: nothing has been heard from it for half an hour, the same half hour after which its history
    /// says it went quiet. One that is answering is here.
    public func isAway(at now: Date) -> Bool {
        lastReplyMs == nil && now.timeIntervalSince(lastSeen) >= PresenceLog.awayAfter
    }
}

/// Who the view shows: by default the devices that are here, and those away only when they are asked for.
public struct Roster: Sendable, Equatable {
    public let here: [DeviceRow]
    public let away: [DeviceRow]

    public init(_ rows: [DeviceRow]) {
        here = rows.filter { !$0.isAway }
        away = rows.filter(\.isAway)
    }

    /// The rows of the list: who is here, or, asked for, those away on their own.
    public func listed(showingAway: Bool) -> [DeviceRow] { showingAway ? away : here }

    /// The devices that stand on the desk: who is here, those away when they are asked for, and the
    /// picked device whichever it is.
    public func onDesk(showingAway: Bool, picked: String?) -> Set<String> {
        var ids = Set(here.map(\.id))
        if showingAway { ids.formUnion(away.map(\.id)) }
        if let picked, away.contains(where: { $0.id == picked }) { ids.insert(picked) }
        return ids
    }
}

extension DeviceKind {
    /// Every kind a person can pick, in the order shown.
    public static let choices: [DeviceKind] = [
        .router, .laptop, .desktop, .phone, .tablet, .watch, .television, .setTopBox, .speaker, .display, .console, .printer,
        .storage, .camera, .doorbell, .chime, .plug, .bulb, .lightSwitch, .thermostat, .sensor, .garage, .hub, .vacuum,
        .litterBox, .petFeeder,
        .oven, .fridge, .dishwasher, .laundry,
    ]

    /// The everyday word for this kind of device.
    public var noun: String {
        switch self {
        case .router: "router"
        case .camera: "camera"
        case .doorbell: "doorbell"
        case .chime: "doorbell chime"
        case .plug: "smart plug"
        case .bulb: "light bulb"
        case .oven: "oven"
        case .fridge: "fridge"
        case .dishwasher: "dishwasher"
        case .television: "television"
        case .setTopBox: "streaming box"
        case .laptop: "laptop"
        case .tablet: "tablet"
        case .phone: "phone"
        case .thermostat: "thermostat"
        case .garage: "garage door opener"
        case .sensor: "sensor"
        case .printer: "printer"
        case .speaker: "speaker"
        case .console: "games console"
        case .desktop: "desktop computer"
        case .storage: "storage drive"
        case .watch: "watch"
        case .hub: "smart home hub"
        case .display: "smart display"
        case .vacuum: "robot vacuum"
        case .litterBox: "litter box"
        case .petFeeder: "pet feeder"
        case .laundry: "washer or dryer"
        case .lightSwitch: "light switch"
        case .unknown: "device"
        }
    }
}
