import Foundation
import Testing

@testable import CoreNetworking

@Suite("SSEParser")
struct SSEParserTests {
    @Test("Parses multi-event stream with CRLF delimiters, comments, id, and retry")
    func parsesStandardAndExtendedSSEFrames() {
        let rawStream =
            "\u{FEFF}: keep-alive heartbeat\r\n"
            + "id: evt-1\r\n"
            + "retry: 3000\r\n"
            + "event: meta\r\n"
            + "data: {\"cached\":false}\r\n"
            + "\r\n"
            + "event: delta\r\n"
            + "data: first line\r\n"
            + "data: second line\r\n"
            + "\r\n"
            + "data: default event message\n\n"

        var parser = SSEParser()
        var events = parser.feed(Data(rawStream.utf8))
        events.append(contentsOf: parser.finish())

        #expect(events.count == 3)
        #expect(events[0] == SSEEvent(event: "meta", data: "{\"cached\":false}", id: "evt-1", retry: 3000))
        #expect(
            events[1] == SSEEvent(event: "delta", data: "first line\nsecond line", id: "evt-1", retry: nil))
        #expect(
            events[2] == SSEEvent(event: "message", data: "default event message", id: "evt-1", retry: nil))
    }

    @Test("Preserves multi-byte Turkish and Arabic UTF-8 sequences when split 1 byte at a time")
    func preservesMultibyteUTF8AcrossSingleByteChunks() {
        let turkishAndArabic =
            "Kur'an'da şükür, sabır, adalet, öğüt, İhsan ve gıybet — وَلَا تَقْرَبُوا الزِّنَا [[17:32]]"
        let payload = "event: delta\ndata: {\"text\":\"\(turkishAndArabic)\"}\n\n"
        let rawBytes = Array(payload.utf8)

        var parser = SSEParser()
        var collected: [SSEEvent] = []
        for byte in rawBytes {
            if let event = parser.feed(byte: byte) {
                collected.append(event)
            }
        }
        collected.append(contentsOf: parser.finish())

        #expect(collected.count == 1)
        #expect(collected[0].event == "delta")
        #expect(collected[0].data == "{\"text\":\"\(turkishAndArabic)\"}")
    }

    @Test("Flushes final unterminated event on EOF without losing data")
    func flushesTrailingEventOnFinish() {
        let raw = "event: done\ndata: {\"finishReason\":\"STOP\"}"
        var parser = SSEParser()
        let duringFeed = parser.feed(Data(raw.utf8))
        let atEOF = parser.finish()

        #expect(duringFeed.isEmpty)
        #expect(atEOF == [SSEEvent(event: "done", data: "{\"finishReason\":\"STOP\"}")])
    }
}
