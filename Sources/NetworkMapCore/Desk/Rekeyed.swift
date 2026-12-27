/// Devices that are known by another id in a later picture of the network, because more was learned about
/// them: one found by its address that has since given a name, say.
public enum Rekeyed {
    /// Old id to new id, for every device that is gone under its old id while a device that was not there
    /// before has one of its addresses.
    public static func ids(from before: [Device], to after: [Device]) -> [String: String] {
        let stayed = Set(after.map(\.id))
        let gone = before.filter { !stayed.contains($0.id) }
        guard !gone.isEmpty else { return [:] }
        let known = Set(before.map(\.id))
        var owner: [IPv4: String] = [:]
        for device in after where !known.contains(device.id) {
            for address in device.addresses where owner[address] == nil { owner[address] = device.id }
        }
        var renamed: [String: String] = [:]
        for device in gone {
            if let new = device.addresses.lazy.compactMap({ owner[$0] }).first { renamed[device.id] = new }
        }
        return renamed
    }
}
