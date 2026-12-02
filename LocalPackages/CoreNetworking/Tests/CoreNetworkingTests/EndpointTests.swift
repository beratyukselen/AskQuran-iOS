import Foundation
import Testing

@testable import CoreNetworking

private struct HealthEndpoint: Endpoint {
    let path: String
    let method: HTTPMethod = .get
    let headers: [String: String] = ["Accept": "application/json"]
    let queryItems: [URLQueryItem]
}

@Suite("Endpoint")
struct EndpointTests {
    @Test("Builds a normalized URLRequest with query items and headers")
    func buildsNormalizedURLRequest() throws {
        let baseURL = try #require(URL(string: "https://api.askquran.app/v1/"))
        let endpoint = HealthEndpoint(
            path: "health",
            queryItems: [URLQueryItem(name: "lang", value: "tr")]
        )

        let request = try endpoint.makeURLRequest(baseURL: baseURL)

        #expect(request.url?.absoluteString == "https://api.askquran.app/v1/health?lang=tr")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    }
}
