import Foundation
import Testing

@testable import CoreNetworking

private struct TestEndpoint: Endpoint {
    let path: String
    let method: HTTPMethod
    let headers: [String: String]
    let body: Data?

    init(
        path: String = "/ask",
        method: HTTPMethod = .post,
        headers: [String: String] = ["Accept": "text/event-stream"],
        body: Data? = nil
    ) {
        self.path = path
        self.method = method
        self.headers = headers
        self.body = body
    }
}

@Suite("URLSessionHTTPClient")
struct URLSessionHTTPClientTests {
    @Test("Streams chunked SSE frames with multi-byte Turkish UTF-8 split across packets")
    func streamsChunkedSSEEventsAcrossUTF8Splits() async throws {
        let host = "sse-\(UUID().uuidString.lowercased()).askquran.test"
        let baseURL = try #require(URL(string: "https://\(host)/functions/v1"))
        let fullPayload =
            "event: meta\ndata: {\"cached\":false}\n\n"
            + "event: delta\ndata: {\"text\":\"Kur'an'da şükür, sabır ve gıybet [[49:12]].\"}\n\n"
            + "event: done\ndata: {\"finishReason\":\"STOP\"}\n\n"

        // Slice every 7 bytes to split multi-byte Turkish characters (`ş`, `ü`, `ı`, `ğ`).
        let allBytes = Array(fullPayload.utf8)
        let chunks = stride(from: 0, to: allBytes.count, by: 7).map { start in
            Data(allBytes[start..<min(start + 7, allBytes.count)])
        }

        MockURLProtocolRegistry.shared.register(host: host) { _ in
            MockHTTPAction(
                statusCode: 200,
                headers: ["Content-Type": "text/event-stream; charset=utf-8"],
                chunks: chunks
            )
        }
        defer { MockURLProtocolRegistry.shared.unregister(host: host) }

        let client = URLSessionHTTPClient(baseURL: baseURL, session: MockURLProtocol.makeMockSession())
        var received: [SSEEvent] = []
        for try await event in client.streamEvents(for: TestEndpoint()) {
            received.append(event)
        }

        #expect(received.count == 3)
        #expect(received[0].event == "meta")
        #expect(received[1].event == "delta")
        #expect(received[1].data.contains("Kur'an'da şükür, sabır ve gıybet [[49:12]]."))
        #expect(received[2].event == "done")
    }

    @Test("Maps HTTP 429 Retry-After header to NetworkError.rateLimited on stream and data")
    func mapsRateLimitErrorWithRetryAfter() async throws {
        let host = "ratelimit-\(UUID().uuidString.lowercased()).askquran.test"
        let baseURL = try #require(URL(string: "https://\(host)/functions/v1"))

        MockURLProtocolRegistry.shared.register(host: host) { _ in
            MockHTTPAction(
                statusCode: 429,
                headers: ["Retry-After": "18", "Content-Type": "application/json"],
                chunks: [Data("{\"code\":\"RATE_LIMITED\",\"message\":\"Slow down\"}".utf8)]
            )
        }
        defer { MockURLProtocolRegistry.shared.unregister(host: host) }

        let client = URLSessionHTTPClient(baseURL: baseURL, session: MockURLProtocol.makeMockSession())

        await #expect(throws: NetworkError.rateLimited(retryAfterSeconds: 18)) {
            _ = try await client.data(for: TestEndpoint(path: "/report"))
        }

        await #expect(throws: NetworkError.rateLimited(retryAfterSeconds: 18)) {
            for try await _ in client.streamEvents(for: TestEndpoint()) {}
        }
    }

    @Test("Maps JSON error envelopes to NetworkError.serverError and plain errors to httpStatusCode")
    func mapsServerErrorEnvelopesAndFallbackStatusCodes() async throws {
        let host = "errors-\(UUID().uuidString.lowercased()).askquran.test"
        let baseURL = try #require(URL(string: "https://\(host)/functions/v1"))

        MockURLProtocolRegistry.shared.register(host: host) { captured in
            if captured.url?.path.hasSuffix("/json-error") == true {
                return MockHTTPAction(
                    statusCode: 400,
                    headers: ["Content-Type": "application/json"],
                    chunks: [Data("{\"code\":\"QUESTION_TOO_SHORT\",\"message\":\"Minimum 3 chars.\"}".utf8)]
                )
            }
            return MockHTTPAction(
                statusCode: 503,
                headers: ["Content-Type": "text/plain"],
                chunks: [Data("Service Unavailable".utf8)]
            )
        }
        defer { MockURLProtocolRegistry.shared.unregister(host: host) }

        let client = URLSessionHTTPClient(baseURL: baseURL, session: MockURLProtocol.makeMockSession())

        await #expect(
            throws: NetworkError.serverError(code: "QUESTION_TOO_SHORT", message: "Minimum 3 chars.")
        ) {
            for try await _ in client.streamEvents(for: TestEndpoint(path: "/json-error")) {}
        }

        await #expect(throws: NetworkError.httpStatusCode(503)) {
            _ = try await client.data(for: TestEndpoint(path: "/plain-error"))
        }
    }

    @Test("Cancelling an active SSE stream terminates promptly and stops underlying URLProtocol")
    func cancelsActiveSSEStreamCleanly() async throws {
        let host = "cancel-\(UUID().uuidString.lowercased()).askquran.test"
        let baseURL = try #require(URL(string: "https://\(host)/functions/v1"))

        MockURLProtocolRegistry.shared.register(host: host) { _ in
            MockHTTPAction(
                statusCode: 200,
                headers: ["Content-Type": "text/event-stream"],
                chunks: [Data("event: delta\ndata: {\"text\":\"first\"}\n\n".utf8)],
                holdOpenAfterChunks: true
            )
        }
        defer { MockURLProtocolRegistry.shared.unregister(host: host) }

        let client = URLSessionHTTPClient(baseURL: baseURL, session: MockURLProtocol.makeMockSession())
        var firstEvent: SSEEvent?

        for try await event in client.streamEvents(for: TestEndpoint()) {
            firstEvent = event
            break
        }

        #expect(firstEvent == SSEEvent(event: "delta", data: "{\"text\":\"first\"}"))

        // Allow URLSession teardown callback to fire after stream termination cancels the task.
        for _ in 0..<20 where !MockURLProtocolRegistry.shared.didStopLoading(for: host) {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(MockURLProtocolRegistry.shared.didStopLoading(for: host))
    }
}
