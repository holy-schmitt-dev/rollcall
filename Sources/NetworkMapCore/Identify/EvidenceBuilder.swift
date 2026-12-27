/// Turns what each source found into evidence, in one place, so every fact has the same key wherever it is read.
public enum EvidenceBuilder {
    /// What one Bonjour service says replaces what the same kind of service said before.
    public static func origin(of record: ServiceRecord) -> String { record.type.lowercased() }

    /// What one UPnP description says replaces what that description said before.
    public static func origin(of device: UPnPDevice) -> String { device.reply.location?.absoluteString ?? "reply" }

    public static func service(_ record: ServiceRecord) -> [Evidence] {
        let origin = origin(of: record)
        var items = [item(.bonjour, "type", record.type, origin), item(.bonjour, "name", record.name, origin)]
        if let host = record.host { items.append(item(.bonjour, "host", host, origin)) }
        for key in record.text.keys.sorted().prefix(64) {
            items.append(item(.bonjour, "text.\(key)", record.text[key] ?? "", origin))
        }
        return items
    }

    public static func upnp(_ device: UPnPDevice) -> [Evidence] {
        var items: [Evidence] = []
        let origin = origin(of: device)
        func add(_ key: String, _ value: String?) {
            if let value, !value.isEmpty { items.append(item(.upnp, key, value, origin)) }
        }
        add("server", device.reply.server)
        add("deviceType", device.description?.deviceType)
        add("manufacturer", device.description?.manufacturer)
        add("modelName", device.description?.modelName)
        add("modelNumber", device.description?.modelNumber)
        add("friendlyName", device.description?.friendlyName)
        add("udn", device.description?.udn)
        return items
    }

    public static func routerName(_ name: String) -> [Evidence] { [item(.routerName, "name", name)] }

    public static func openPorts(_ ports: [Int]) -> [Evidence] { ports.map { item(.port, "open", String($0)) } }

    public static func web(_ head: WebHead) -> [Evidence] {
        var items: [Evidence] = []
        if let server = head.server, !server.isEmpty { items.append(item(.web, "server", server)) }
        if let title = head.title, !title.isEmpty { items.append(item(.web, "title", title)) }
        return items
    }

    public static func greeting(_ text: String, port: Int) -> [Evidence] { [item(.greeting, String(port), text)] }

    /// A device chooses these values, so none is kept longer than a line.
    private static func item(_ source: EvidenceSource, _ key: String, _ value: String, _ origin: String? = nil) -> Evidence {
        Evidence(source: source, key: String(key.prefix(80)), value: String(value.prefix(200)), origin: origin.map { String($0.prefix(200)) })
    }
}
