import Foundation

/// Action returned by a deterministic `MockURLProtocol` handler for a test-scoped host.
struct MockHTTPAction: Sendable {
    let statusCode: Int
    let headers: [String: String]
    let chunks: [Data]
    let holdOpenAfterChunks: Bool

    init(
        statusCode: Int = 200,
        headers: [String: String] = [:],
        chunks: [Data] = [],
        holdOpenAfterChunks: Bool = false
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.chunks = chunks
        self.holdOpenAfterChunks = holdOpenAfterChunks
    }
}

/// Captured snapshot of a `URLRequest` received by `MockURLProtocol` (including drained `httpBodyStream`).
struct CapturedRequest: Sendable {
    let url: URL?
    let method: String?
    let headers: [String: String]
    let body: Data?
}

/// Thread-safe, host-keyed registry allowing parallel Swift Testing suites to mock `URLSession`
/// deterministically with zero cross-test global state collisions under Swift 6 strict concurrency.
final class MockURLProtocolRegistry: @unchecked Sendable {
    typealias Handler = @Sendable (CapturedRequest) throws -> MockHTTPAction

    static let shared = MockURLProtocolRegistry()

    private let lock = NSLock()
    private var handlers: [String: Handler] = [:]
    private var stoppedHosts: Set<String> = []

    func register(host: String, handler: @escaping Handler) {
        lock.lock()
        handlers[host] = handler
        stoppedHosts.remove(host)
        lock.unlock()
    }

    func unregister(host: String) {
        lock.lock()
        handlers.removeValue(forKey: host)
        lock.unlock()
    }

    func handler(for host: String) -> Handler? {
        lock.lock()
        defer { lock.unlock() }
        return handlers[host]
    }

    func recordStopLoading(for host: String) {
        lock.lock()
        stoppedHosts.insert(host)
        lock.unlock()
    }

    func didStopLoading(for host: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stoppedHosts.contains(host)
    }
}

/// Custom `URLProtocol` subclass for deterministic offline `URLSession` & SSE streaming tests.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url, let host = url.host else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        guard let handler = MockURLProtocolRegistry.shared.handler(for: host) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }

        let captured = CapturedRequest(
            url: request.url,
            method: request.httpMethod,
            headers: request.allHTTPHeaderFields ?? [:],
            body: Self.readBody(from: request)
        )

        do {
            let action = try handler(captured)
            guard
                let httpResponse = HTTPURLResponse(
                    url: url,
                    statusCode: action.statusCode,
                    httpVersion: "HTTP/1.1",
                    headerFields: action.headers
                )
            else {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotParseResponse))
                return
            }

            client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
            for chunk in action.chunks {
                client?.urlProtocol(self, didLoad: chunk)
            }
            if !action.holdOpenAfterChunks {
                client?.urlProtocolDidFinishLoading(self)
            }
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {
        if let host = request.url?.host {
            MockURLProtocolRegistry.shared.recordStopLoading(for: host)
        }
    }

    /// Creates a test-isolated `URLSession` routed exclusively through `MockURLProtocol`.
    static func makeMockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    /// Drains `httpBodyStream` when `URLSession` strips `httpBody` on `URLProtocol` requests.
    private static func readBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return nil
        }

        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let bytesRead = stream.read(&buffer, maxLength: buffer.count)
            guard bytesRead > 0 else {
                break
            }
            data.append(buffer, count: bytesRead)
        }
        return data.isEmpty ? nil : data
    }
}
