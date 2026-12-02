import CoreNetworking
import Foundation
import QuranCore

/// Root dependency assembly graph using pure Swift protocol-based constructor injection.
@MainActor
final class AppDependencyContainer {
    let environment: AppEnvironment
    let httpClient: any HTTPClientProtocol
    let language: SupportedLanguage

    init(
        environment: AppEnvironment = .live(),
        httpClient: (any HTTPClientProtocol)? = nil,
        language: SupportedLanguage = .resolved()
    ) {
        self.environment = environment
        self.httpClient = httpClient ?? URLSessionHTTPClient(baseURL: environment.apiBaseURL)
        self.language = language
    }

    func makeChatHomeViewModel() -> ChatHomeViewModel {
        ChatHomeViewModel(language: language)
    }
}
