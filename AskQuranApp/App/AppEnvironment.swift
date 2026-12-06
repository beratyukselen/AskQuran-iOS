import Foundation

/// Runtime environment configuration resolved from non-secret build settings (`Info.plist`).
struct AppEnvironment: Sendable, Equatable {
    let apiBaseURL: URL

    static let fallbackBaseURL = URL(staticString: "https://api.askquran.example/functions/v1")

    static func live(bundle: Bundle = .main) -> AppEnvironment {
        if let rawURL = bundle.object(forInfoDictionaryKey: "AskQuranAPIBaseURL") as? String,
            let parsedURL = URL(string: rawURL),
            parsedURL.scheme != nil
        {
            return AppEnvironment(apiBaseURL: parsedURL)
        }
        return AppEnvironment(apiBaseURL: fallbackBaseURL)
    }
}

private extension URL {
    init(staticString: StaticString) {
        guard let url = URL(string: "\(staticString)") else {
            preconditionFailure("Invalid static URL literal: \(staticString)")
        }
        self = url
    }
}
