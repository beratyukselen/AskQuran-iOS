import Foundation

/// Role in a multi-turn conversation sent to `/ask`.
public enum AskConversationRole: String, Codable, Sendable, Equatable {
    case user
    case assistant
}

/// A prior conversation turn sent as context to `/ask`.
public struct AskConversationTurn: Codable, Sendable, Equatable {
    public let role: AskConversationRole
    public let content: String

    public init(role: AskConversationRole, content: String) {
        self.role = role
        self.content = content
    }
}

/// Request DTO for `POST /functions/v1/ask`.
public struct AskRequestPayload: Encodable, Sendable, Equatable {
    public let question: String
    public let language: String
    public let history: [AskConversationTurn]

    public init(
        question: String,
        language: String,
        history: [AskConversationTurn] = []
    ) {
        self.question = question
        self.language = language
        self.history = history
    }
}

/// Streaming endpoint targeting `POST /ask` on the Supabase BFF.
public struct AskEndpoint: Endpoint {
    public let path = "/ask"
    public let method: HTTPMethod = .post
    public let headers: [String: String]
    public let body: Data?

    public init(payload: AskRequestPayload, clientIdentifier: String? = nil) throws(NetworkError) {
        var requestHeaders: [String: String] = [
            "Content-Type": "application/json",
            "Accept": "text/event-stream",
        ]
        if let clientIdentifier, !clientIdentifier.isEmpty {
            requestHeaders["X-AskQuran-Client-Id"] = clientIdentifier
        }
        self.headers = requestHeaders

        do {
            self.body = try JSONEncoder().encode(payload)
        } catch {
            throw .decodingFailed
        }
    }
}
