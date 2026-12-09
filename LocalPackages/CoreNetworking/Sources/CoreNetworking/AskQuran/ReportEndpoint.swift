import Foundation

/// Report categories supported by `POST /functions/v1/report` for App Store compliance.
public enum ResponseReportReason: String, Codable, Sendable, CaseIterable, Equatable {
    case inaccurateCitation = "inaccurate_citation"
    case nonQuranicSource = "non_quranic_source"
    case inappropriateTone = "inappropriate_tone"
    case technicalError = "technical_error"
    case other = "other"
}

/// Request DTO for `POST /functions/v1/report`.
public struct ResponseReportPayload: Encodable, Sendable, Equatable {
    public let language: String
    public let question: String
    public let answer: String
    public let citedReferences: [String]
    public let reason: ResponseReportReason
    public let details: String?

    public init(
        language: String,
        question: String,
        answer: String,
        citedReferences: [String],
        reason: ResponseReportReason,
        details: String? = nil
    ) {
        self.language = language
        self.question = question
        self.answer = answer
        self.citedReferences = citedReferences
        self.reason = reason
        self.details = details
    }
}

/// Endpoint targeting `POST /report` on the Supabase BFF.
public struct ReportEndpoint: Endpoint {
    public let path = "/report"
    public let method: HTTPMethod = .post
    public let headers: [String: String] = [
        "Content-Type": "application/json",
        "Accept": "application/json",
    ]
    public let body: Data?

    public init(payload: ResponseReportPayload) throws(NetworkError) {
        do {
            self.body = try JSONEncoder().encode(payload)
        } catch {
            throw .decodingFailed
        }
    }
}
