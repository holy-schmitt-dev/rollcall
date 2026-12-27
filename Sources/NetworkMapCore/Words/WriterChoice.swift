import Foundation

/// Where this Mac is now, as far as a writer on another machine is concerned.
public struct WriterPlace: Sendable, Equatable {
    /// The network's name for itself, when it has one the app can recognise again.
    public let network: String?
    public let subnet: Subnet?

    public init(network: String?, subnet: Subnet?) {
        self.network = network
        self.subnet = subnet
    }
}

/// Which writer puts devices into words: the owner's choice in Settings.
public enum WriterChoice: Sendable, Equatable {
    /// Apple's on-device model, when this Mac has it.
    case apple
    /// A model server on this Mac or this network, such as Ollama or LM Studio.
    case server(address: String, model: String)
    /// The app's own wording only.
    case none

    private static let kind = "writer.kind"
    private static let address = "writer.address"
    private static let model = "writer.model"
    private static let network = "writer.network"

    /// The network a server on another machine was chosen on.
    public static func chosenOn(in defaults: UserDefaults) -> String? { defaults.string(forKey: network) }

    /// The saved choice; Apple's model until another is made. A server choice that could not be used
    /// (no model, or an address that is not on this Mac or this network) reads as none.
    public static func load(from defaults: UserDefaults) -> WriterChoice {
        switch defaults.string(forKey: kind) {
        case "none":
            return .none
        case "server":
            let address = defaults.string(forKey: address) ?? ""
            let model = (defaults.string(forKey: model) ?? "").trimmingCharacters(in: .whitespaces)
            guard !model.isEmpty, ModelServerAddress(address) != nil else { return .none }
            return .server(address: address, model: model)
        default:
            return .apple
        }
    }

    /// `chosenOn` is the network a server on another machine is being chosen on, when that network names itself.
    public func save(to defaults: UserDefaults, chosenOn: String? = nil) {
        defaults.removeObject(forKey: Self.network)
        switch self {
        case .apple:
            defaults.set("apple", forKey: Self.kind)
        case .none:
            defaults.set("none", forKey: Self.kind)
        case .server(let address, let model):
            defaults.set("server", forKey: Self.kind)
            defaults.set(address, forKey: Self.address)
            defaults.set(model, forKey: Self.model)
            if let chosenOn { defaults.set(chosenOn, forKey: Self.network) }
        }
    }

    /// The writer this choice stands for, or nil when descriptions come from the app's own wording.
    ///
    /// A server on this Mac goes wherever the Mac goes. One on another machine is used only on the
    /// network it was chosen on, and only while its address is inside the network this Mac is on: the
    /// same address somewhere else is some other machine, and a device's facts are not for it.
    public func writer(appleIsReady: Bool, here: WriterPlace? = nil, chosenOn: String? = nil) -> (any DeviceWriter)? {
        switch self {
        case .apple:
            return appleIsReady ? AppleWriter() : nil
        case .none:
            return nil
        case .server(let address, let model):
            let model = model.trimmingCharacters(in: .whitespaces)
            guard !model.isEmpty, let address = ModelServerAddress(address) else { return nil }
            if !address.isOnThisMac {
                guard let here, let network = here.network, network == chosenOn, address.isWithin(here.subnet) else { return nil }
            }
            return ServerWriter(address: address, model: model)
        }
    }
}
