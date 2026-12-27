import Foundation

/// What a UPnP device says about itself in its description file.
public struct UPnPDescription: Sendable, Equatable {
    public struct Service: Sendable, Equatable {
        public let type: String
        public let controlURL: String

        public init(type: String, controlURL: String) {
            self.type = type
            self.controlURL = controlURL
        }
    }

    public let friendlyName: String?
    public let manufacturer: String?
    public let modelName: String?
    public let modelNumber: String?
    public let deviceType: String?
    public let udn: String?
    public let services: [Service]

    /// Nil when the file is not complete, well-formed XML with a device in it.
    public static func parse(_ data: Data) -> UPnPDescription? {
        guard !data.isEmpty else { return nil }
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), reader.sawDevice else { return nil }
        return UPnPDescription(
            friendlyName: reader.fields["friendlyName"], manufacturer: reader.fields["manufacturer"],
            modelName: reader.fields["modelName"], modelNumber: reader.fields["modelNumber"],
            deviceType: reader.fields["deviceType"], udn: reader.fields["UDN"], services: reader.services)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var fields: [String: String] = [:]
        var services: [Service] = []
        var sawDevice = false
        private var openDevices = 0
        private var inService = false
        private var serviceType: String?
        private var controlURL: String?
        private var text = ""

        private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            switch local(elementName) {
            case "device":
                openDevices += 1
                sawDevice = true
            case "service":
                inService = true
                serviceType = nil
                controlURL = nil
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            text = ""
            let name = local(elementName)
            switch name {
            case "device":
                openDevices -= 1
            case "service":
                if let serviceType { services.append(Service(type: serviceType, controlURL: controlURL ?? "")) }
                inService = false
            case "serviceType" where inService:
                serviceType = value
            case "controlURL" where inService:
                controlURL = value
            case "friendlyName", "manufacturer", "modelName", "modelNumber", "deviceType", "UDN":
                // The outermost device describes the thing itself; nested devices are its parts.
                if openDevices == 1, fields[name] == nil, !value.isEmpty { fields[name] = value }
            default:
                break
            }
        }
    }
}
