import Foundation

/// Stream metadata emitted by the `/ask` BFF before prose deltas begin.
public struct AskStreamMetadata: Decodable, Sendable, Equatable {
    public let cached: Bool
    public let model: String
    public let promptVersion: String
    public let retrievedCount: Int
    public let crisisGuardrail: Bool

    public init(
        cached: Bool,
        model: String,
        promptVersion: String,
        retrievedCount: Int,
        crisisGuardrail: Bool = false
    ) {
        self.cached = cached
        self.model = model
        self.promptVersion = promptVersion
        self.retrievedCount = retrievedCount
        self.crisisGuardrail = crisisGuardrail
    }

    private enum CodingKeys: String, CodingKey {
        case cached
        case model
        case promptVersion
        case retrievedCount
        case crisisGuardrail
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.cached = try container.decode(Bool.self, forKey: .cached)
        self.model = try container.decode(String.self, forKey: .model)
        self.promptVersion = try container.decode(String.self, forKey: .promptVersion)
        self.retrievedCount = try container.decode(Int.self, forKey: .retrievedCount)
        self.crisisGuardrail =
            try container.decodeIfPresent(Bool.self, forKey: .crisisGuardrail) ?? false
    }
}

/// Strongly typed events emitted by `POST /functions/v1/ask`.
public enum AskStreamEvent: Sendable, Equatable {
    case meta(AskStreamMetadata)
    case delta(String)
    case citations([String])
    case followUps([String])
    case done(finishReason: String)
    case serverError(code: String, message: String)
}

/// Decodes raw `SSEEvent` frames into strongly typed `AskStreamEvent` values.
public enum AskStreamEventDecoder: Sendable {
    private struct DeltaPayload: Decodable {
        let text: String
    }

    private struct CitationsPayload: Decodable {
        let references: [String]
    }

    private struct FollowUpsPayload: Decodable {
        let suggestions: [String]
    }

    private struct DonePayload: Decodable {
        let finishReason: String
    }

    private struct ErrorPayload: Decodable {
        let code: String
        let message: String
    }

    /// Decodes a known `/ask` SSE frame, returning `nil` for unknown forward-compatible event names.
    public static func decode(_ sseEvent: SSEEvent) throws(NetworkError) -> AskStreamEvent? {
        guard let payloadData = sseEvent.data.data(using: .utf8) else {
            throw .decodingFailed
        }

        let decoder = JSONDecoder()
        do {
            switch sseEvent.event {
            case "meta":
                let metadata = try decoder.decode(AskStreamMetadata.self, from: payloadData)
                return .meta(metadata)
            case "delta":
                let delta = try decoder.decode(DeltaPayload.self, from: payloadData)
                return .delta(delta.text)
            case "citations":
                let citations = try decoder.decode(CitationsPayload.self, from: payloadData)
                return .citations(citations.references)
            case "followups":
                let followUps = try decoder.decode(FollowUpsPayload.self, from: payloadData)
                return .followUps(followUps.suggestions)
            case "done":
                let done = try decoder.decode(DonePayload.self, from: payloadData)
                return .done(finishReason: done.finishReason)
            case "error":
                let serverError = try decoder.decode(ErrorPayload.self, from: payloadData)
                return .serverError(code: serverError.code, message: serverError.message)
            default:
                return nil
            }
        } catch {
            throw .decodingFailed
        }
    }
}
