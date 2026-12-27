import Foundation

/// A model server on this Mac or this network that speaks the common chat API (Ollama, LM Studio and
/// llama.cpp all do). Nothing is sent to it but the app's instructions and one device's brief.
public enum ModelServer {
    /// A local model can take a while to load before its first answer.
    static let patience: Duration = .seconds(90)

    /// The models a server has, or nil when nothing there answers like a model server.
    public static func models(at address: ModelServerAddress) async -> [String]? {
        guard let reply = await LocalHTTP.request(address.base.appending(path: "v1/models")),
              reply.status == 200 || reply.status == 206,
              let object = try? JSONSerialization.jsonObject(with: reply.body) as? [String: Any],
              let data = object["data"] as? [[String: Any]]
        else { return nil }
        return data.compactMap { $0["id"] as? String }
    }
}

/// Puts a device into words with a model on a server the user pointed the app at.
public struct ServerWriter: DeviceWriter {
    public enum Failure: Error, Equatable {
        case unreachable
        case status(Int)
        case unreadable
    }

    public let id: String
    public let label: String
    private let address: ModelServerAddress
    private let model: String

    public init(address: ModelServerAddress, model: String) {
        self.address = address
        self.model = model
        id = "server:\(address.base.absoluteString)|\(model)"
        label = model
    }

    public func tell(_ brief: DeviceBrief) async throws -> RawTelling {
        let asked: [String: Any] = [
            "model": model, "temperature": 0, "stream": false, "max_tokens": 800,
            "messages": [
                ["role": "system", "content": WriterPrompt.instructions + "\n\n" + WriterPrompt.answerShape],
                ["role": "user", "content": WriterPrompt.question(brief)],
            ],
        ]
        let body = try JSONSerialization.data(withJSONObject: asked)
        let reply = await LocalHTTP.request(
            address.base.appending(path: "v1/chat/completions"), method: "POST", headers: ["Content-Type": "application/json"],
            body: body, timeout: ModelServer.patience)
        guard let reply else { throw Failure.unreachable }
        guard reply.status == 200 else { throw Failure.status(reply.status) }
        guard let object = try? JSONSerialization.jsonObject(with: reply.body) as? [String: Any],
              let choices = object["choices"] as? [[String: Any]], let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String, let telling = WriterPrompt.parse(content)
        else { throw Failure.unreadable }
        return telling
    }
}
