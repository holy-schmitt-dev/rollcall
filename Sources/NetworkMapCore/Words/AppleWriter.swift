import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Whether Apple's on-device model can be used on this Mac right now, and what to tell the user if not.
public enum AppleModelStatus: Sendable, Equatable {
    case ready, turnedOff, notEligible, downloading, wrongLanguage, missing

    public var isReady: Bool { self == .ready }

    public var sentence: String {
        switch self {
        case .ready: "Ready. It runs on this Mac and nothing is sent anywhere."
        case .turnedOff: "Apple Intelligence is turned off on this Mac. Turn it on in System Settings to use it; until then the app uses its own wording."
        case .notEligible: "This Mac can't run Apple Intelligence, so the app uses its own wording."
        case .downloading: "Apple's model is still downloading. The app uses its own wording until it is ready."
        case .wrongLanguage: "Apple's model can't write in English on this Mac yet, so the app uses its own wording."
        case .missing: "Apple's model isn't available on this version of macOS, so the app uses its own wording."
        }
    }

    public static var current: AppleModelStatus {
        #if canImport(FoundationModels)
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available: return model.supportsLocale(Locale(identifier: "en_US")) ? .ready : .wrongLanguage
        case .unavailable(.deviceNotEligible): return .notEligible
        case .unavailable(.appleIntelligenceNotEnabled): return .turnedOff
        case .unavailable(.modelNotReady): return .downloading
        case .unavailable: return .missing
        }
        #else
        return .missing
        #endif
    }
}

/// Apple's on-device model. It runs on this Mac; Apple's cloud model is never used.
public struct AppleWriter: DeviceWriter {
    public let id = "apple"
    public let label = "Apple's on-device model"

    public init() {}

    public func tell(_ brief: DeviceBrief) async throws -> RawTelling {
        #if canImport(FoundationModels)
        // A new session for each device: one device's facts must never colour the next one's description.
        let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: WriterPrompt.instructions)
        let answer = try await session.respond(
            to: WriterPrompt.question(brief), generating: AppleAnswer.self,
            options: GenerationOptions(temperature: 0, maximumResponseTokens: 220))
        return RawTelling(
            sentences: answer.content.sentences, kind: answer.content.kind, used: answer.content.used, because: answer.content.because)
        #else
        throw Unavailable()
        #endif
    }

    struct Unavailable: Error {}
}

#if canImport(FoundationModels)
@Generable(description: "What one device on a home network is, in plain words")
struct AppleAnswer {
    @Guide(description: "What kind of thing the device is, or 'not known'", .anyOf(AppleAnswer.kinds))
    var kind: String
    @Guide(description: "The few words from the facts that show what kind it is, exactly as written there. Empty when not known")
    var because: String
    @Guide(description: "One or two short, plain sentences. The first starts with a phrase for what the device is, not with 'It is' or 'This device'. Only the facts given")
    var sentences: String
    @Guide(description: "The numbers of the facts that were used", .maximumCount(8))
    var used: [Int]

    static let kinds: [String] = DeviceKind.choices.map(\.noun) + ["not known"]
}
#endif
