import Foundation

/// Protocol-oriented HTTP client boundary for dependency inversion and offline testing.
public protocol HTTPClientProtocol: Sendable {
    func data(for endpoint: any Endpoint) async throws(NetworkError) -> Data
}

/// Native `URLSession`-backed HTTP client.
/// SSE streaming support (`AsyncThrowingStream`) is added in Phase 3.
public final class URLSessionHTTPClient: HTTPClientProtocol, Sendable {
    private let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    public func data(for endpoint: any Endpoint) async throws(NetworkError) -> Data {
        let request = try endpoint.makeURLRequest(baseURL: baseURL)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw .cancelled
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw .cancelled
        } catch {
            throw .transportError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw .invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw .httpStatusCode(httpResponse.statusCode)
        }

        return data
    }
}
