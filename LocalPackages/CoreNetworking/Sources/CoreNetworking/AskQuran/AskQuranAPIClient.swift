import Foundation

/// High-level BFF client boundary injected into AskQuran UseCases and ViewModels.
public protocol AskQuranAPIClientProtocol: Sendable {
    func ask(_ payload: AskRequestPayload) -> AsyncThrowingStream<AskStreamEvent, any Error>
    func submitReport(_ payload: ResponseReportPayload) async throws(NetworkError)
}

/// Production BFF client that translates raw SSE frames and JSON payloads into typed domain events.
public final class AskQuranAPIClient: AskQuranAPIClientProtocol, Sendable {
    private let httpClient: any HTTPClientProtocol

    public init(httpClient: any HTTPClientProtocol) {
        self.httpClient = httpClient
    }

    public func ask(_ payload: AskRequestPayload) -> AsyncThrowingStream<AskStreamEvent, any Error> {
        let httpClient = self.httpClient

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let endpoint = try AskEndpoint(payload: payload)
                    for try await rawEvent in httpClient.streamEvents(for: endpoint) {
                        try Task.checkCancellation()
                        guard let decoded = try AskStreamEventDecoder.decode(rawEvent) else {
                            continue
                        }

                        if case .serverError(let code, let message) = decoded {
                            continuation.finish(
                                throwing: NetworkError.serverError(code: code, message: message)
                            )
                            return
                        }

                        continuation.yield(decoded)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: NetworkError.cancelled)
                } catch let networkError as NetworkError {
                    continuation.finish(throwing: networkError)
                } catch {
                    continuation.finish(throwing: NetworkError.transportError(error.localizedDescription))
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func submitReport(_ payload: ResponseReportPayload) async throws(NetworkError) {
        let endpoint = try ReportEndpoint(payload: payload)
        _ = try await httpClient.data(for: endpoint)
    }
}
