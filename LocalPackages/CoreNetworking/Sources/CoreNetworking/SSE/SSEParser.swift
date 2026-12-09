import Foundation

/// A single decoded Server-Sent Event frame according to the WHATWG EventSource specification.
public struct SSEEvent: Sendable, Equatable {
    /// Event type from `event:` field, defaulting to `"message"` when omitted.
    public let event: String

    /// Joined payload from one or more `data:` lines (`\n`-delimited).
    public let data: String

    /// Optional event identifier from `id:`.
    public let id: String?

    /// Optional reconnection time in milliseconds from `retry:`.
    public let retry: Int?

    public init(
        event: String = "message",
        data: String,
        id: String? = nil,
        retry: Int? = nil
    ) {
        self.event = event
        self.data = data
        self.id = id
        self.retry = retry
    }
}

/// Incremental, UTF-8-safe byte-level parser for `text/event-stream` responses.
///
/// Buffers raw bytes until `\n` (`0x0A`) line terminators so multi-byte UTF-8
/// characters (such as Turkish `ş`, `ğ`, `ı`, `İ` or Arabic script) split across
/// arbitrary TCP chunk boundaries are never corrupted.
public struct SSEParser: Sendable {
    private static let lineFeed: UInt8 = 0x0A
    private static let carriageReturn: UInt8 = 0x0D

    private var lineByteBuffer: [UInt8] = []
    private var currentEventName: String?
    private var currentDataLines: [String] = []
    private var currentID: String?
    private var currentRetry: Int?
    private var hasSeenFirstLine = false

    public init() {}

    /// Feeds a single raw byte and returns a completed `SSEEvent` if a frame boundary was reached.
    public mutating func feed(byte: UInt8) -> SSEEvent? {
        if byte == Self.lineFeed {
            return processBufferedLine()
        }
        lineByteBuffer.append(byte)
        return nil
    }

    /// Feeds an arbitrary chunk of UTF-8 bytes and returns all completed `SSEEvent` frames.
    public mutating func feed(_ bytes: some Sequence<UInt8>) -> [SSEEvent] {
        var events: [SSEEvent] = []
        for byte in bytes {
            if let event = feed(byte: byte) {
                events.append(event)
            }
        }
        return events
    }

    /// Flushes any trailing unterminated line and pending event when the byte stream reaches EOF.
    public mutating func finish() -> [SSEEvent] {
        var events: [SSEEvent] = []
        if !lineByteBuffer.isEmpty, let event = processBufferedLine() {
            events.append(event)
        }
        if let pending = dispatchCurrentEvent() {
            events.append(pending)
        }
        return events
    }

    private mutating func processBufferedLine() -> SSEEvent? {
        if lineByteBuffer.last == Self.carriageReturn {
            lineByteBuffer.removeLast()
        }

        // Strip UTF-8 BOM (EF BB BF) if present at the very start of the stream.
        if !hasSeenFirstLine {
            hasSeenFirstLine = true
            if lineByteBuffer.count >= 3,
                lineByteBuffer[0] == 0xEF,
                lineByteBuffer[1] == 0xBB,
                lineByteBuffer[2] == 0xBF
            {
                lineByteBuffer.removeFirst(3)
            }
        }

        let line = String(decoding: lineByteBuffer, as: UTF8.self)
        lineByteBuffer.removeAll(keepingCapacity: true)

        if line.isEmpty {
            return dispatchCurrentEvent()
        }

        // Lines beginning with `:` are SSE comments / keep-alive heartbeats.
        if line.hasPrefix(":") {
            return nil
        }

        let field: String
        let value: String
        if let colonIndex = line.firstIndex(of: ":") {
            field = String(line[..<colonIndex])
            var valueStart = line.index(after: colonIndex)
            // Per WHATWG SSE spec, strip at most one leading ASCII space after `:`.
            if valueStart < line.endIndex, line[valueStart] == " " {
                valueStart = line.index(after: valueStart)
            }
            value = String(line[valueStart...])
        } else {
            field = line
            value = ""
        }

        switch field {
        case "event":
            currentEventName = value
        case "data":
            currentDataLines.append(value)
        case "id":
            if !value.contains("\u{0000}") {
                currentID = value
            }
        case "retry":
            if let retryMs = Int(value), retryMs >= 0 {
                currentRetry = retryMs
            }
        default:
            break
        }

        return nil
    }

    private mutating func dispatchCurrentEvent() -> SSEEvent? {
        defer {
            currentEventName = nil
            currentDataLines.removeAll(keepingCapacity: true)
            currentRetry = nil
        }

        guard !currentDataLines.isEmpty else {
            return nil
        }

        let eventName = (currentEventName?.isEmpty == false) ? (currentEventName ?? "message") : "message"
        return SSEEvent(
            event: eventName,
            data: currentDataLines.joined(separator: "\n"),
            id: currentID,
            retry: currentRetry
        )
    }
}
