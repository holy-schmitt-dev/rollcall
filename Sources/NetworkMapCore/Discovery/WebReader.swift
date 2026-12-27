import Foundation

public protocol WebReading: Sendable {
    /// One GET of a device's front page. Nil when it does not answer.
    func head(of address: IPv4, port: Int, secure: Bool) async -> WebHead?
}

public struct LiveWebReader: WebReading {
    public init() {}

    public func head(of address: IPv4, port: Int, secure: Bool) async -> WebHead? {
        guard let url = URL(string: "\(secure ? "https" : "http")://\(address):\(port)/"),
              let reply = await LocalHTTP.request(url)
        else { return nil }
        return WebHead.make(status: reply.status, headers: reply.headers, body: reply.body)
    }
}
