import Foundation

/// How much a device says about itself, for the "Says" column.
public enum SaysLevel: String, Sendable {
    case modelAndSoftware = "Model and software"
    case makerAndModel = "Maker and model"
    case name = "A name"
    case type = "Its type"
    case nothing = "Nothing"
}

/// Everything known about one device on one network.
public struct Device: Identifiable, Sendable, Codable, Equatable {
    /// The hardware address text when known, else `host:<name>`, else `ip:<address>`.
    public var id: String
    public var hardwareAddress: HardwareAddress?
    public var addresses: [IPv4]
    public var evidence: [Evidence]
    public var maker: String?
    /// Who made its radio, when the hardware address names a company that makes Wi-Fi chips for other brands.
    public var partMaker: String?
    public var kind: DeviceKind
    public var kindIsGuess: Bool
    public var deviceName: String?
    public var model: String?
    public var userName: String?
    public var userKind: DeviceKind?
    /// The brand as the owner typed it. It outranks the maker the app worked out, which `maker` then holds.
    public var userMaker: String?
    public var firstSeen: Date
    public var lastSeen: Date
    public var lastReplyMs: Double?
    public var openPorts: [Int]

    public init(
        id: String, hardwareAddress: HardwareAddress? = nil, addresses: [IPv4] = [], evidence: [Evidence] = [],
        maker: String? = nil, partMaker: String? = nil, kind: DeviceKind = .unknown, kindIsGuess: Bool = false, deviceName: String? = nil,
        model: String? = nil, userName: String? = nil, userKind: DeviceKind? = nil, userMaker: String? = nil, firstSeen: Date, lastSeen: Date,
        lastReplyMs: Double? = nil, openPorts: [Int] = []
    ) {
        self.id = id
        self.hardwareAddress = hardwareAddress
        self.addresses = addresses
        self.evidence = evidence
        self.maker = maker
        self.partMaker = partMaker
        self.kind = kind
        self.kindIsGuess = kindIsGuess
        self.deviceName = deviceName
        self.model = model
        self.userName = userName
        self.userKind = userKind
        self.userMaker = userMaker
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
        self.lastReplyMs = lastReplyMs
        self.openPorts = openPorts
    }

    /// The user's name for it, else the name it gives itself, else a generic one.
    public var displayName: String {
        if let userName, !userName.isEmpty { return userName }
        if let deviceName, !deviceName.isEmpty { return deviceName }
        let maker = maker.flatMap { $0.isEmpty ? nil : $0 }
        // With no name of its own it is called what it is: "iPhone", "Samsung television", "Camera".
        if effectiveKind != .unknown {
            let what = effectiveKind.called(by: maker)
            return maker == nil ? what.prefix(1).uppercased() + what.dropFirst() : what
        }
        if let maker { return "Unnamed \(maker) device" }
        return "Unknown device"
    }

    /// The user's choice of kind outranks what the rules worked out.
    public var effectiveKind: DeviceKind { userKind ?? kind }

    public var says: SaysLevel {
        if model != nil, evidence.contains(where: \.isSoftwareVersion) { return .modelAndSoftware }
        if model != nil, maker != nil { return .makerAndModel }
        if deviceName != nil || model != nil { return .name }
        if kind != .unknown { return .type }
        return .nothing
    }
}
