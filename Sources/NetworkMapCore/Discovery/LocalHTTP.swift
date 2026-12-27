import Foundation

struct HTTPReply: Sendable {
    let status: Int
    let headers: [String: String]
    let body: Data
}

/// The one way the app speaks HTTP to a device: no redirects followed, no cookies, no credentials,
/// no proxy, at most 64 KB read and about 3 seconds waited (longer only where a caller says a
/// device is known to be slow, as routers are with questions about themselves).
enum LocalHTTP {
    /// For a device's pages: 3 seconds to start answering, 6 in all.
    private static let session = makeSession(wholeReply: 6)
    /// For questions a caller gives longer to (see `request`'s `timeout`).
    private static let patientSession = makeSession(wholeReply: 20)
    /// For a model server the user pointed the app at, which may load a model before it answers.
    private static let slowSession = makeSession(wholeReply: 120)

    private static func makeSession(wholeReply: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = wholeReply
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.connectionProxyDictionary = [:]
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration, delegate: Gatekeeper(), delegateQueue: nil)
    }

    static func request(
        _ url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil, timeout: Duration = Bounds.time
    ) async -> HTTPReply? {
        let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        var request = URLRequest(url: url, timeoutInterval: seconds)
        request.httpMethod = method
        request.httpBody = body
        if method == "GET" { request.setValue("bytes=0-\(Bounds.bytes - 1)", forHTTPHeaderField: "Range") }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }

        let session = timeout > .seconds(20) ? slowSession : timeout > Bounds.time ? patientSession : session
        guard let (bytes, response) = try? await session.bytes(for: request), let http = response as? HTTPURLResponse
        else { return nil }
        var received = Data()
        let deadline = ContinuousClock.now + timeout
        do {
            for try await byte in bytes {
                received.append(byte)
                if received.count >= Bounds.bytes || (received.count % 1024 == 0 && ContinuousClock.now > deadline) { break }
            }
        } catch {}  // a device that stops mid-page still told us what it sent so far
        bytes.task.cancel()

        var fields: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String { fields[name.lowercased()] = value }
        }
        return HTTPReply(status: http.statusCode, headers: fields, body: received)
    }

    private final class Gatekeeper: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            nil
        }

        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
            -> (URLSession.AuthChallengeDisposition, URLCredential?)
        {
            // Home devices sign their own certificates. Accept that for local addresses only; never answer a login.
            let space = challenge.protectionSpace
            if space.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = space.serverTrust,
               IPv4(space.host)?.isPrivate == true
            {
                return (.useCredential, URLCredential(trust: trust))
            }
            return (.performDefaultHandling, nil)
        }
    }
}
