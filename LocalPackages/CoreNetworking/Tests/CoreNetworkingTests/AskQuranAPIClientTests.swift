import Foundation
import Testing

@testable import CoreNetworking

@Suite("AskQuranAPIClient")
struct AskQuranAPIClientTests {
    @Test("Decodes full /ask SSE stream end-to-end and verifies outbound JSON request")
    func streamsTypedAskEventsAndEncodesRequestPayload() async throws {
        let host = "ask-\(UUID().uuidString.lowercased()).askquran.test"
        let baseURL = try #require(URL(string: "https://\(host)/functions/v1"))

        let capturedBox = LockedBox<CapturedRequest?>(nil)
        let ssePayload = [
            "event: meta\ndata: {\"cached\":false,\"model\":\"gemini-3.5-flash-lite\",\"promptVersion\":\"v1\",\"retrievedCount\":14}\n\n",
            "event: future_unknown_event\ndata: {\"ignored\":true}\n\n",
            "event: delta\ndata: {\"text\":\"Kur'an metnine göre zina yasaklanmıştır \"}\n\n",
            "event: delta\ndata: {\"text\":\"[[17:32]].\"}\n\n",
            "event: citations\ndata: {\"references\":[\"17:32\",\"24:2\"]}\n\n",
            "event: followups\ndata: {\"suggestions\":[\"Zina sonrası tövbe nasıl geçer?\",\"İffetle ilgili ayetler nelerdir?\"]}\n\n",
            "event: done\ndata: {\"finishReason\":\"STOP\"}\n\n",
        ].joined()

        MockURLProtocolRegistry.shared.register(host: host) { captured in
            capturedBox.set(captured)
            return MockHTTPAction(
                statusCode: 200,
                headers: ["Content-Type": "text/event-stream; charset=utf-8"],
                chunks: [Data(ssePayload.utf8)]
            )
        }
        defer { MockURLProtocolRegistry.shared.unregister(host: host) }

        let httpClient = URLSessionHTTPClient(baseURL: baseURL, session: MockURLProtocol.makeMockSession())
        let apiClient = AskQuranAPIClient(httpClient: httpClient)

        let payload = AskRequestPayload(
            question: "Zina gerçekten günah mı?",
            language: "tr",
            history: [
                AskConversationTurn(role: .user, content: "Önceki soru"),
                AskConversationTurn(role: .assistant, content: "Önceki yanıt"),
            ]
        )

        var events: [AskStreamEvent] = []
        for try await event in apiClient.ask(payload) {
            events.append(event)
        }

        #expect(events.count == 6)
        #expect(
            events[0]
                == .meta(
                    AskStreamMetadata(
                        cached: false,
                        model: "gemini-3.5-flash-lite",
                        promptVersion: "v1",
                        retrievedCount: 14,
                        crisisGuardrail: false
                    )
                )
        )
        #expect(events[1] == .delta("Kur'an metnine göre zina yasaklanmıştır "))
        #expect(events[2] == .delta("[[17:32]]."))
        #expect(events[3] == .citations(["17:32", "24:2"]))
        #expect(
            events[4] == .followUps(["Zina sonrası tövbe nasıl geçer?", "İffetle ilgili ayetler nelerdir?"]))
        #expect(events[5] == .done(finishReason: "STOP"))

        let captured = try #require(capturedBox.get())
        #expect(captured.method == "POST")
        #expect(captured.url?.path == "/functions/v1/ask")
        #expect(captured.headers["Accept"] == "text/event-stream")
        #expect(captured.headers["Content-Type"] == "application/json")

        let bodyData = try #require(captured.body)
        let json = try #require(try JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        #expect(json["question"] as? String == "Zina gerçekten günah mı?")
        #expect(json["language"] as? String == "tr")
        #expect((json["history"] as? [[String: String]])?.count == 2)
    }

    @Test("Decodes crisis guardrail metadata flag and surfaces mid-stream SSE error events")
    func handlesCrisisMetadataAndMidStreamErrors() async throws {
        let host = "midstream-\(UUID().uuidString.lowercased()).askquran.test"
        let baseURL = try #require(URL(string: "https://\(host)/functions/v1"))

        let ssePayload =
            "event: meta\ndata: {\"cached\":false,\"model\":\"safety-guardrail\",\"promptVersion\":\"v1\",\"retrievedCount\":0,\"crisisGuardrail\":true}\n\n"
            + "event: delta\ndata: {\"text\":\"Partial text\"}\n\n"
            + "event: error\ndata: {\"code\":\"UPSTREAM_ERROR\",\"message\":\"Temporary failure\"}\n\n"

        MockURLProtocolRegistry.shared.register(host: host) { _ in
            MockHTTPAction(
                statusCode: 200,
                headers: ["Content-Type": "text/event-stream"],
                chunks: [Data(ssePayload.utf8)]
            )
        }
        defer { MockURLProtocolRegistry.shared.unregister(host: host) }

        let httpClient = URLSessionHTTPClient(baseURL: baseURL, session: MockURLProtocol.makeMockSession())
        let apiClient = AskQuranAPIClient(httpClient: httpClient)

        var received: [AskStreamEvent] = []
        var caughtError: NetworkError?

        do {
            for try await event in apiClient.ask(AskRequestPayload(question: "Test?", language: "en")) {
                received.append(event)
            }
        } catch let error as NetworkError {
            caughtError = error
        }

        #expect(received.count == 2)
        if case .meta(let meta) = received[0] {
            #expect(meta.crisisGuardrail == true)
            #expect(meta.model == "safety-guardrail")
        } else {
            Issue.record("Expected meta event first")
        }
        #expect(received[1] == .delta("Partial text"))
        #expect(caughtError == .serverError(code: "UPSTREAM_ERROR", message: "Temporary failure"))
    }

    @Test("Submits App Store compliance reports to POST /report with exact JSON schema")
    func submitsReportPayload() async throws {
        let host = "report-\(UUID().uuidString.lowercased()).askquran.test"
        let baseURL = try #require(URL(string: "https://\(host)/functions/v1"))
        let capturedBox = LockedBox<CapturedRequest?>(nil)

        MockURLProtocolRegistry.shared.register(host: host) { captured in
            capturedBox.set(captured)
            return MockHTTPAction(
                statusCode: 201,
                headers: ["Content-Type": "application/json"],
                chunks: [Data("{\"status\":\"recorded\"}".utf8)]
            )
        }
        defer { MockURLProtocolRegistry.shared.unregister(host: host) }

        let httpClient = URLSessionHTTPClient(baseURL: baseURL, session: MockURLProtocol.makeMockSession())
        let apiClient = AskQuranAPIClient(httpClient: httpClient)

        try await apiClient.submitReport(
            ResponseReportPayload(
                language: "tr",
                question: "Kabir azabı var mı?",
                answer: "Kur'an metninde doğrudan geçmemektedir [[40:46]].",
                citedReferences: ["40:46"],
                reason: .inaccurateCitation,
                details: "Bağlam kontrolü"
            )
        )

        let captured = try #require(capturedBox.get())
        #expect(captured.method == "POST")
        #expect(captured.url?.path == "/functions/v1/report")

        let bodyData = try #require(captured.body)
        let json = try #require(try JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        #expect(json["reason"] as? String == "inaccurate_citation")
        #expect(json["citedReferences"] as? [String] == ["40:46"])
        #expect(json["details"] as? String == "Bağlam kontrolü")
    }

    @Test("Throws NetworkError.decodingFailed on malformed SSE JSON frame")
    func rejectsMalformedSSEJSONPayload() {
        let corrupted = SSEEvent(event: "delta", data: "{not-valid-json")
        #expect(throws: NetworkError.decodingFailed) {
            _ = try AskStreamEventDecoder.decode(corrupted)
        }
    }
}

private final class LockedBox<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func set(_ newValue: Value) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
