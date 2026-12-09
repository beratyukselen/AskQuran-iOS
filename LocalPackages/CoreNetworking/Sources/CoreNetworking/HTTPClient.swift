import Foundation

/// Protocol-oriented HTTP client boundary supporting standard requests and SSE streaming.
public protocol HTTPClientProtocol: Sendable {
    func data(for endpoint: any Endpoint) async throws(NetworkError) -> Data
    func streamEvents(for endpoint: any Endpoint) -> AsyncThrowingStream<SSEEvent, any Error>
}

/// Server JSON error payload returned by AskQuran BFF endpoints on 4xx/5xx responses.
private struct ServerErrorEnvelope: Decodable {
    let code: String
    let message: String
}

/// Native `URLSession`-backed HTTP & Server-Sent Events (SSE) client.
public final class URLSessionHTTPClient: HTTPClientProtocol, Sendable {
    private static let maxErrorBodyBytes = 4_096

    private let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL, session: URLSession = URLSessionHTTPClient.makeDefaultSession()) {
        self.baseURL = baseURL
        self.session = session
    }

    /// Creates a `URLSession` tuned for responsive SSE streaming and prompt offline detection.
    public static func makeDefaultSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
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

        if let failure = Self.mapHTTPFailure(response: httpResponse, body: data) {
            throw failure
        }

        return data
    }

    public func streamEvents(for endpoint: any Endpoint) -> AsyncThrowingStream<SSEEvent, any Error> {
        let baseURL = self.baseURL
        let session = self.session

        return AsyncThrowingStream { continuation in
            let streamTask = Task {
                do {
                    let request = try endpoint.makeURLRequest(baseURL: baseURL)
                    let (bytes, response) = try await session.bytes(for: request)

                    guard let httpResponse = response as? HTTPURLResponse else {
                        continuation.finish(throwing: NetworkError.invalidResponse)
                        return
                    }

                    guard (200...299).contains(httpResponse.statusCode) else {
                        var errorBytes: [UInt8] = []
                        for try await byte in bytes {
                            errorBytes.append(byte)
                            if errorBytes.count >= Self.maxErrorBodyBytes {
                                break
                            }
                        }
                        let errorBody = Data(errorBytes)
                        let failure =
                            Self.mapHTTPFailure(response: httpResponse, body: errorBody)
                            ?? .httpStatusCode(httpResponse.statusCode)
                        continuation.finish(throwing: failure)
                        return
                    }

                    var parser = SSEParser()
                    for try await byte in bytes {
                        try Task.checkCancellation()
                        if let event = parser.feed(byte: byte) {
                            continuation.yield(event)
                        }
                    }

                    for trailing in parser.finish() {
                        continuation.yield(trailing)
                    }

                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: NetworkError.cancelled)
                } catch let urlError as URLError where urlError.code == .cancelled {
                    continuation.finish(throwing: NetworkError.cancelled)
                } catch let networkError as NetworkError {
                    continuation.finish(throwing: networkError)
                } catch {
                    continuation.finish(throwing: NetworkError.transportError(error.localizedDescription))
                }
            }

            continuation.onTermination = { _ in
                streamTask.cancel()
            }
        }
    }

    private static func mapHTTPFailure(response: HTTPURLResponse, body: Data) -> NetworkError? {
        guard !(200...299).contains(response.statusCode) else {
            return nil
        }

        if response.statusCode == 429 {
            let retryAfter = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
            return .rateLimited(retryAfterSeconds: retryAfter)
        }

        if !body.isEmpty,
            let envelope = try? JSONDecoder().decode(ServerErrorEnvelope.self, from: body)
        {
            return .serverError(code: envelope.code, message: envelope.message)
        }

        return .httpStatusCode(response.statusCode)
    }
}
