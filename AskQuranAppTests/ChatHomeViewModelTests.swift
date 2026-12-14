import CoreNetworking
import Foundation
import QuranCore
import Testing

@testable import AskQuranApp

private final class MockAskQuranAPIClient: AskQuranAPIClientProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var askHandler: @Sendable (AskRequestPayload) -> AsyncThrowingStream<AskStreamEvent, any Error>
    private var reportError: NetworkError?
    private var recordedAskPayloads: [AskRequestPayload] = []
    private var recordedReports: [ResponseReportPayload] = []

    init(
        askHandler:
            @escaping @Sendable (AskRequestPayload) -> AsyncThrowingStream<AskStreamEvent, any Error> = { _ in
                AsyncThrowingStream { $0.finish() }
            },
        reportError: NetworkError? = nil
    ) {
        self.askHandler = askHandler
        self.reportError = reportError
    }

    func setAskHandler(
        _ handler: @escaping @Sendable (AskRequestPayload) -> AsyncThrowingStream<AskStreamEvent, any Error>
    ) {
        lock.withLock {
            askHandler = handler
        }
    }

    func ask(_ payload: AskRequestPayload) -> AsyncThrowingStream<AskStreamEvent, any Error> {
        let handler = lock.withLock {
            recordedAskPayloads.append(payload)
            return askHandler
        }
        return handler(payload)
    }

    func submitReport(_ payload: ResponseReportPayload) async throws(NetworkError) {
        let errorToThrow = lock.withLock {
            recordedReports.append(payload)
            return reportError
        }
        if let errorToThrow {
            throw errorToThrow
        }
    }

    func askPayloads() -> [AskRequestPayload] {
        lock.withLock { recordedAskPayloads }
    }

    func reports() -> [ResponseReportPayload] {
        lock.withLock { recordedReports }
    }
}

private func makeBundledRepository() throws -> SQLiteQuranRepository {
    let url = try #require(Bundle.main.url(forResource: "quran", withExtension: "sqlite"))
    return try SQLiteQuranRepository(databaseURL: url)
}

@MainActor
private func makeTestPreferences(language: SupportedLanguage = .turkish) -> AppPreferences {
    let suiteName = "askquran.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    return AppPreferences(userDefaults: defaults, fallbackLanguage: language)
}

@MainActor
private func makeInMemoryStore() throws -> SwiftDataUserDataStore {
    let container = try SwiftDataUserDataStore.makeModelContainer(inMemory: true)
    return SwiftDataUserDataStore(modelContainer: container)
}

@Suite("ChatHomeViewModel")
@MainActor
struct ChatHomeViewModelTests {
    @Test("Streams SSE answer, hydrates verified verses from SQLite, and auto-saves to SwiftData")
    func streamsAnswerHydratesVersesAndPersistsConversation() async throws {
        let repository = try makeBundledRepository()
        let store = try makeInMemoryStore()
        let preferences = makeTestPreferences(language: .turkish)

        let apiClient = MockAskQuranAPIClient(askHandler: { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(
                    .meta(
                        AskStreamMetadata(
                            cached: false,
                            model: "gemini-3.5-flash-lite",
                            promptVersion: "v1",
                            retrievedCount: 14
                        )
                    )
                )
                continuation.yield(.delta("Kur'an metnine göre zina yasaktır [[17:32]]. "))
                continuation.yield(.delta("Ayrıca sabır vurgulanır [[2:153]]."))
                continuation.yield(.citations(["17:32", "2:153", "1:99"]))
                continuation.yield(
                    .followUps([
                        "Zina sonrası tövbe nasıl anlatılır?",
                        "İffetle ilgili diğer ayetler neler?",
                        "Üçüncü öneri?",
                        "Dördüncü elenmeli?",
                    ])
                )
                continuation.yield(.done(finishReason: "STOP"))
                continuation.finish()
            }
        })

        let viewModel = ChatHomeViewModel(
            preferences: preferences,
            apiClient: apiClient,
            quranRepository: repository,
            hydrateCitationsUseCase: HydrateCitationsUseCase(repository: repository),
            userDataStore: store
        )

        let task = try #require(viewModel.sendQuestion("Zina gerçekten günah mı?"))
        await task.value

        #expect(!viewModel.isStreaming)
        #expect(viewModel.messages.count == 2)
        #expect(viewModel.messages[0].role == .user)
        #expect(viewModel.messages[0].text == "Zina gerçekten günah mı?")

        let assistant = viewModel.messages[1]
        #expect(assistant.role == .assistant)
        #expect(assistant.status == .completed)
        #expect(assistant.citedReferences.map(\.identifier) == ["17:32", "2:153"])
        #expect(assistant.hydratedVerses.map(\.reference.identifier) == ["17:32", "2:153"])
        #expect(assistant.hydratedVerses[0].translatorID == 105)
        #expect(
            assistant.followUpSuggestions
                == [
                    "Zina sonrası tövbe nasıl anlatılır?",
                    "İffetle ilgili diğer ayetler neler?",
                    "Üçüncü öneri?",
                ]
        )
        #expect(!assistant.hydratedVerses[0].arabicText.isEmpty)
        #expect(!assistant.hydratedVerses[0].translationText.isEmpty)

        // Verify conversation was persisted automatically and reloads with fresh SQLite hydration.
        let savedConversations = try store.fetchConversations()
        #expect(savedConversations.count == 1)
        #expect(savedConversations[0].title == "Zina gerçekten günah mı?")

        let reloadedVM = ChatHomeViewModel(
            preferences: preferences,
            apiClient: apiClient,
            quranRepository: repository,
            hydrateCitationsUseCase: HydrateCitationsUseCase(repository: repository),
            userDataStore: store
        )
        await reloadedVM.loadConversation(id: savedConversations[0].id)
        #expect(reloadedVM.messages.count == 2)
        #expect(reloadedVM.messages[1].hydratedVerses.map(\.reference.identifier) == ["17:32", "2:153"])

        // Switching language in preferences re-hydrates verse cards to Mustafa Khattab (EN, 112).
        preferences.languageOverride = .english
        await reloadedVM.handlePreferencesChanged()
        #expect(reloadedVM.messages[1].hydratedVerses[0].translatorID == 112)
    }

    @Test("Handles crisis guardrail response with zero verse cards and flags isCrisisGuardrail")
    func handlesCrisisGuardrailCleanly() async throws {
        let repository = try makeBundledRepository()
        let store = try makeInMemoryStore()
        let apiClient = MockAskQuranAPIClient(askHandler: { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(
                    .meta(
                        AskStreamMetadata(
                            cached: false,
                            model: "safety-guardrail",
                            promptVersion: "v1",
                            retrievedCount: 0,
                            crisisGuardrail: true
                        )
                    )
                )
                continuation.yield(.delta("Lütfen 112 ile iletişime geçin."))
                continuation.yield(.citations([]))
                continuation.yield(.done(finishReason: "CRISIS_GUARDRAIL"))
                continuation.finish()
            }
        })

        let viewModel = ChatHomeViewModel(
            preferences: makeTestPreferences(language: .turkish),
            apiClient: apiClient,
            quranRepository: repository,
            hydrateCitationsUseCase: HydrateCitationsUseCase(repository: repository),
            userDataStore: store
        )

        let task = try #require(viewModel.sendQuestion("Yaşamak istemiyorum"))
        await task.value

        let assistant = try #require(viewModel.messages.last)
        #expect(assistant.isCrisisGuardrail)
        #expect(assistant.hydratedVerses.isEmpty)
        #expect(assistant.status == .completed)
    }

    @Test("Maps rate-limit failure cleanly and retries preceding question on demand")
    func handlesRateLimitAndRetriesCleanly() async throws {
        let repository = try makeBundledRepository()
        let store = try makeInMemoryStore()
        let apiClient = MockAskQuranAPIClient(askHandler: { _ in
            AsyncThrowingStream { continuation in
                continuation.finish(throwing: NetworkError.rateLimited(retryAfterSeconds: 15))
            }
        })

        let viewModel = ChatHomeViewModel(
            preferences: makeTestPreferences(language: .turkish),
            apiClient: apiClient,
            quranRepository: repository,
            hydrateCitationsUseCase: HydrateCitationsUseCase(repository: repository),
            userDataStore: store
        )

        let failedTask = try #require(viewModel.sendQuestion("Sabır ayetleri?"))
        await failedTask.value

        let failedAssistant = try #require(viewModel.messages.last)
        #expect(failedAssistant.status == .failed(.rateLimited(retryAfterSeconds: 15)))

        apiClient.setAskHandler { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.delta("Sabır hakkında [[2:153]]."))
                continuation.yield(.citations(["2:153"]))
                continuation.yield(.done(finishReason: "STOP"))
                continuation.finish()
            }
        }

        let retryTask = try #require(viewModel.retryMessage(id: failedAssistant.id))
        await retryTask.value

        #expect(viewModel.messages.count == 2)
        #expect(viewModel.messages[1].status == .completed)
        #expect(viewModel.messages[1].hydratedVerses.map(\.reference.identifier) == ["2:153"])
    }

    @Test("Stops an active stream while preserving partial prose and sends history on follow-up")
    func stopsStreamingAndPreservesHistoryOnFollowUp() async throws {
        let repository = try makeBundledRepository()
        let store = try makeInMemoryStore()
        let apiClient = MockAskQuranAPIClient(askHandler: { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.delta("Kısmi yanıt [[2:153]]"))
                // Leave open until cancelled.
            }
        })

        let viewModel = ChatHomeViewModel(
            preferences: makeTestPreferences(language: .turkish),
            apiClient: apiClient,
            quranRepository: repository,
            hydrateCitationsUseCase: HydrateCitationsUseCase(repository: repository),
            userDataStore: store
        )

        _ = viewModel.sendQuestion("İlk soru")
        for _ in 0..<20 where viewModel.messages.last?.text.isEmpty != false {
            try await Task.sleep(for: .milliseconds(15))
        }

        viewModel.stopStreaming()
        #expect(!viewModel.isStreaming)
        #expect(viewModel.messages.last?.status == .stopped)
        #expect(viewModel.messages.last?.text == "Kısmi yanıt [[2:153]]")

        apiClient.setAskHandler { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.delta("Devam yanıtı."))
                continuation.yield(.done(finishReason: "STOP"))
                continuation.finish()
            }
        }

        let followUpTask = try #require(viewModel.sendQuestion("İkinci soru"))
        await followUpTask.value

        let payloads = apiClient.askPayloads()
        #expect(payloads.count == 2)
        #expect(payloads[1].history.count == 2)
        #expect(payloads[1].history[0] == AskConversationTurn(role: .user, content: "İlk soru"))
        #expect(
            payloads[1].history[1] == AskConversationTurn(role: .assistant, content: "Kısmi yanıt [[2:153]]"))

        let lastAssistant = try #require(viewModel.messages.last)
        viewModel.openReportSheet(for: lastAssistant)
        #expect(viewModel.reportingTarget?.question == "İkinci soru")
        #expect(viewModel.reportingTarget?.answer == "Devam yanıtı.")
    }

    @Test("Toggles verse bookmarks and updates bookmarkedIdentifiers immediately")
    func togglesBookmarksLive() throws {
        let repository = try makeBundledRepository()
        let store = try makeInMemoryStore()
        let viewModel = ChatHomeViewModel(
            preferences: makeTestPreferences(language: .turkish),
            apiClient: MockAskQuranAPIClient(),
            quranRepository: repository,
            hydrateCitationsUseCase: HydrateCitationsUseCase(repository: repository),
            userDataStore: store
        )

        let ref = try #require(VerseReference(surah: 2, ayah: 188))
        #expect(!viewModel.bookmarkedIdentifiers.contains("2:188"))

        viewModel.toggleBookmark(for: ref)
        #expect(viewModel.bookmarkedIdentifiers.contains("2:188"))

        viewModel.toggleBookmark(for: ref)
        #expect(!viewModel.bookmarkedIdentifiers.contains("2:188"))
    }
}

@Suite("VerseContext & Report ViewModels")
@MainActor
struct VerseContextAndReportViewModelTests {
    @Test("VerseContextViewModel loads ±3 surrounding verses and toggles bookmarks")
    func loadsSurroundingContextAndTogglesBookmark() async throws {
        let repository = try makeBundledRepository()
        let store = try makeInMemoryStore()
        let reference = try #require(VerseReference(surah: 17, ayah: 32))

        let viewModel = VerseContextViewModel(
            reference: reference,
            language: .turkish,
            fetchVerseContextUseCase: FetchVerseContextUseCase(repository: repository),
            quranRepository: repository,
            userDataStore: store
        )

        await viewModel.load()

        if case .loaded(let context) = viewModel.state {
            #expect(context.surah.id == 17)
            #expect(context.target.reference == reference)
            #expect(context.verses.map(\.reference.ayah) == [29, 30, 31, 32, 33, 34, 35])
        } else {
            Issue.record("Expected loaded verse context")
        }

        viewModel.toggleBookmark(for: reference)
        #expect(viewModel.bookmarkedIdentifiers.contains("17:32"))
        #expect(try store.bookmarkedIdentifiers().contains("17:32"))
    }

    @Test("ReportResponseViewModel submits structured report and handles failures cleanly")
    func submitsReportAndSurfacesFailure() async throws {
        let reference = try #require(VerseReference(surah: 40, ayah: 46))
        let target = ReportTarget(
            id: UUID(),
            question: "Kabir azabı var mı?",
            answer: "Kur'an metninde doğrudan geçmemektedir [[40:46]].",
            citedReferences: [reference],
            language: .turkish
        )

        let successClient = MockAskQuranAPIClient()
        let viewModel = ReportResponseViewModel(target: target, apiClient: successClient)
        viewModel.selectedReason = .nonQuranicSource
        viewModel.detailsText = "  Test note  "

        let succeeded = await viewModel.submit()
        #expect(succeeded)
        #expect(!viewModel.didFail)

        let submitted = try #require(successClient.reports().first)
        #expect(submitted.reason == .nonQuranicSource)
        #expect(submitted.citedReferences == ["40:46"])
        #expect(submitted.details == "Test note")

        let failingClient = MockAskQuranAPIClient(reportError: .httpStatusCode(500))
        let failingVM = ReportResponseViewModel(target: target, apiClient: failingClient)
        let failedResult = await failingVM.submit()
        #expect(!failedResult)
        #expect(failingVM.didFail)
    }
}
