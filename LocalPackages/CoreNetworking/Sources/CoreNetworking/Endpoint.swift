import Foundation

/// Standard HTTP methods supported by `CoreNetworking`.
public enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
}

/// Typed networking errors surfaced across the data layer.
public enum NetworkError: Error, Sendable, Equatable {
    case invalidURL
    case invalidResponse
    case httpStatusCode(Int)
    case rateLimited(retryAfterSeconds: Int?)
    case serverError(code: String, message: String)
    case decodingFailed
    case cancelled
    case transportError(String)
}

/// Declarative definition of an HTTP API endpoint.
public protocol Endpoint: Sendable {
    var path: String { get }
    var method: HTTPMethod { get }
    var headers: [String: String] { get }
    var queryItems: [URLQueryItem] { get }
    var body: Data? { get }
}

public extension Endpoint {
    var headers: [String: String] { [:] }
    var queryItems: [URLQueryItem] { [] }
    var body: Data? { nil }

    /// Builds a `URLRequest` relative to the configured API base URL.
    func makeURLRequest(baseURL: URL) throws(NetworkError) -> URLRequest {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: true) else {
            throw .invalidURL
        }

        let normalizedBase =
            components.path.hasSuffix("/")
            ? String(components.path.dropLast())
            : components.path
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        components.path = normalizedBase + normalizedPath

        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }

        guard let url = components.url else {
            throw .invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.httpBody = body
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        return request
    }
}
