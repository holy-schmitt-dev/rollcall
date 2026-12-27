import Foundation

/// Which devices stand on the New tray: those first seen after the network had been looked over once in
/// full, until the user picks them.
public struct NewArrivals: Sendable, Equatable, Codable {
    /// When the network was first heard out in full, and when it was first looked over closely in full.
    public private(set) var listened: Date?
    public private(set) var looked: Date?
    /// Arrivals the user has picked, which are no longer news.
    public private(set) var picked: Set<String>

    public init() {
        picked = []
    }

    /// Notes that a full pass at this level has finished. Only the first time counts.
    public mutating func settle(_ level: ScanLevel, at now: Date) {
        switch level {
        case .listen: if listened == nil { listened = now }
        case .lookClosely: if looked == nil { looked = now }
        }
    }

    /// A close look sees everything listening does, so once one has finished it is the line for both.
    private var line: Date? { looked ?? listened }

    public func isNew(_ device: Device) -> Bool {
        guard let line else { return false }
        return device.firstSeen > line && !picked.contains(device.id)
    }

    /// While the network is being looked over closely for the first time nothing is new: what the sweep
    /// turns up was there all along.
    public func isNew(_ device: Device, during level: ScanLevel) -> Bool {
        if level == .lookClosely, looked == nil { return false }
        return isNew(device)
    }

    /// A device that is now known by another id is still the same device: a pick stays with it.
    public mutating func follow(_ renamed: [String: String]) {
        for (old, new) in renamed where picked.remove(old) != nil { picked.insert(new) }
    }

    public mutating func pick(_ device: Device) {
        if isNew(device) { picked.insert(device.id) }
    }

    /// Forgets picks of devices that are no longer known.
    public mutating func prune(to ids: Set<String>) {
        picked.formIntersection(ids)
    }
}
