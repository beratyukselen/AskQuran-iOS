import CoreNetworking
import Foundation
import QuranCore
import Testing

@testable import AskQuranApp

private struct StubHTTPClient: HTTPClientProtocol {
    func data(for endpoint: any Endpoint) async throws(NetworkError) -> Data {
        Data()
    }

    func streamEvents(for endpoint: any Endpoint) -> AsyncThrowingStream<SSEEvent, any Error> {
        AsyncThrowingStream { continuation in
            continuation.finish()
        }
    }
}

@Suite("AppDependencyContainer")
struct AppDependencyContainerTests {
    @Test("Builds ChatHomeViewModel with injected language and cold-start prompts")
    @MainActor
    func buildsChatHomeViewModelWithInjectedLanguage() {
        let environment = AppEnvironment(apiBaseURL: AppEnvironment.fallbackBaseURL)
        let container = AppDependencyContainer(
            environment: environment,
            httpClient: StubHTTPClient(),
            language: .turkish,
            inMemoryPersistence: true
        )

        let viewModel = container.makeChatHomeViewModel()

        #expect(viewModel.language == .turkish)
        #expect(viewModel.suggestedPrompts.count == 3)
    }

    @Test("Resolves live API base URL from host Info.plist without secrets")
    func resolvesLiveEnvironmentFromHostBundle() {
        let environment = AppEnvironment.live()
        #expect(environment.apiBaseURL.scheme == "https")
        #expect(environment.apiBaseURL.absoluteString.hasSuffix(".supabase.co/functions/v1"))
    }

    @Test("Falls back cleanly when bundle omits AskQuranAPIBaseURL")
    func fallsBackWhenKeyIsMissing() {
        let environment = AppEnvironment.live(bundle: Bundle(for: BundleToken.self))
        #expect(environment.apiBaseURL == AppEnvironment.fallbackBaseURL)
    }
}

private final class BundleToken {}
