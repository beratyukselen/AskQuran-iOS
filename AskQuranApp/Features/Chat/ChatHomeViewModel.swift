import CoreNetworking
import Foundation
import Observation
import QuranCore

/// Presentation model coordinating live SSE streaming, incremental local SQLite citation hydration,
/// cancellation, retries, `±3` verse context inspection, and App Store response reporting.
@Observable
@MainActor
final class ChatHomeViewModel {
    struct SuggestedPrompt: Identifiable, Hashable, Sendable {
        let id: String
        let localizationKey: String
    }

    private static let maxHistoryTurns = 6

    let language: SupportedLanguage
    let suggestedPrompts: [SuggestedPrompt]

    private let apiClient: any AskQuranAPIClientProtocol
    private let quranRepository: any QuranRepositoryProtocol
    private let hydrateCitationsUseCase: HydrateCitationsUseCase

    var messages: [ChatMessage] = []
    var draftText: String = ""
    var showArabicText: Bool = true
    var selectedContextReference: VerseReference?
    var reportingTarget: ReportTarget?
    var showReportConfirmationBanner: Bool = false
    private(set) var isStreaming: Bool = false

    private var activeTranslatorID: Int?
    private var streamTask: Task<Void, Never>?

    var canSendDraft: Bool {
        !isStreaming && !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(
        language: SupportedLanguage,
        apiClient: any AskQuranAPIClientProtocol,
        quranRepository: any QuranRepositoryProtocol,
        hydrateCitationsUseCase: HydrateCitationsUseCase
    ) {
        self.language = language
        self.apiClient = apiClient
        self.quranRepository = quranRepository
        self.hydrateCitationsUseCase = hydrateCitationsUseCase
        self.suggestedPrompts = [
            SuggestedPrompt(id: "patience", localizationKey: "chat.suggestion.patience"),
            SuggestedPrompt(id: "justice", localizationKey: "chat.suggestion.justice"),
            SuggestedPrompt(id: "gratitude", localizationKey: "chat.suggestion.gratitude"),
        ]
    }

    /// Sends the current `draftText` and clears the composer immediately.
    func sendDraft() {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return
        }
        draftText = ""
        sendQuestion(trimmed)
    }

    /// Starts streaming a grounded Quran-only answer for `question`.
    @discardableResult
    func sendQuestion(_ rawQuestion: String) -> Task<Void, Never>? {
        let question = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else {
            return nil
        }

        cancelActiveStream(markAsStopped: true)
        showReportConfirmationBanner = false

        let historyPayload = buildRecentHistory()
        let userMessage = ChatMessage(role: .user, text: question, status: .completed)
        let assistantMessageID = UUID()
        let assistantPlaceholder = ChatMessage(
            id: assistantMessageID,
            role: .assistant,
            text: "",
            status: .streaming
        )

        messages.append(userMessage)
        messages.append(assistantPlaceholder)
        isStreaming = true

        let requestPayload = AskRequestPayload(
            question: question,
            language: language.rawValue,
            history: historyPayload
        )

        let task = Task { [weak self] in
            guard let self else { return }
            await self.consumeStream(payload: requestPayload, assistantMessageID: assistantMessageID)
        }
        streamTask = task
        return task
    }

    /// Cancels the in-flight SSE stream while preserving partial prose and already-hydrated verses.
    func stopStreaming() {
        cancelActiveStream(markAsStopped: true)
    }

    /// Retries a failed assistant response by re-sending its preceding user question.
    @discardableResult
    func retryMessage(id assistantMessageID: UUID) -> Task<Void, Never>? {
        guard
            let assistantIndex = messages.firstIndex(where: { $0.id == assistantMessageID }),
            assistantIndex > 0,
            messages[assistantIndex - 1].role == .user
        else {
            return nil
        }

        let questionToRetry = messages[assistantIndex - 1].text
        messages.removeSubrange((assistantIndex - 1)...assistantIndex)
        return sendQuestion(questionToRetry)
    }

    /// Clears the active conversation and cancels any running stream.
    func startNewConversation() {
        cancelActiveStream(markAsStopped: false)
        messages.removeAll()
        draftText = ""
        selectedContextReference = nil
        reportingTarget = nil
        showReportConfirmationBanner = false
    }

    /// Opens the offline `±3` surrounding-verse context sheet for a tapped citation or card.
    func openVerseContext(for reference: VerseReference) {
        selectedContextReference = reference
    }

    /// Opens the App Store compliance reporting sheet paired with the triggering user question.
    func openReportSheet(for assistantMessage: ChatMessage) {
        guard assistantMessage.role == .assistant, !assistantMessage.text.isEmpty else {
            return
        }

        let matchingQuestion: String
        if let index = messages.firstIndex(where: { $0.id == assistantMessage.id }),
            let priorUser = messages[..<index].last(where: { $0.role == .user })
        {
            matchingQuestion = priorUser.text
        } else {
            matchingQuestion = ""
        }

        reportingTarget = ReportTarget(
            id: assistantMessage.id,
            question: matchingQuestion,
            answer: assistantMessage.text,
            citedReferences: assistantMessage.citedReferences,
            language: language
        )
    }

    /// Marks the report confirmation banner visible after `ReportResponseSheet` succeeds.
    func handleReportSubmitted() {
        reportingTarget = nil
        showReportConfirmationBanner = true
    }

    private func consumeStream(payload: AskRequestPayload, assistantMessageID: UUID) async {
        defer {
            isStreaming = false
            streamTask = nil
        }

        do {
            for try await event in apiClient.ask(payload) {
                try Task.checkCancellation()

                switch event {
                case .meta(let metadata):
                    updateMessage(id: assistantMessageID) { message in
                        message.wasCached = metadata.cached
                        message.isCrisisGuardrail = metadata.crisisGuardrail
                    }

                case .delta(let chunk):
                    var extractedReferences: [VerseReference] = []
                    var previousCount = 0
                    updateMessage(id: assistantMessageID) { message in
                        message.text.append(chunk)
                        previousCount = message.citedReferences.count
                        extractedReferences = VerseCitationParser.extractReferences(from: message.text)
                        if extractedReferences.count > previousCount {
                            message.citedReferences = extractedReferences
                        }
                    }

                    // Incrementally hydrate newly completed citation tokens from local SQLite (<5ms).
                    if extractedReferences.count > previousCount {
                        await hydrateVerses(
                            for: assistantMessageID,
                            references: extractedReferences
                        )
                    }

                case .citations(let rawReferences):
                    let parsed = rawReferences.compactMap { VerseReference(identifier: $0) }
                    var mergedReferences: [VerseReference] = []
                    updateMessage(id: assistantMessageID) { message in
                        mergedReferences = mergeUniqueReferences(
                            primary: parsed,
                            secondary: VerseCitationParser.extractReferences(from: message.text)
                        )
                        message.citedReferences = mergedReferences
                    }
                    await hydrateVerses(for: assistantMessageID, references: mergedReferences)

                case .done:
                    var finalReferences: [VerseReference] = []
                    updateMessage(id: assistantMessageID) { message in
                        let parsedFromText = VerseCitationParser.extractReferences(from: message.text)
                        finalReferences = mergeUniqueReferences(
                            primary: message.citedReferences,
                            secondary: parsedFromText
                        )
                        message.citedReferences = finalReferences
                        message.status = .completed
                    }
                    await hydrateVerses(for: assistantMessageID, references: finalReferences)

                case .serverError(_, let serverMessage):
                    updateMessage(id: assistantMessageID) { message in
                        message.status = .failed(.server(message: serverMessage))
                    }
                    return
                }
            }

            // Ensure status settles cleanly if server closes stream without explicit `done`.
            updateMessage(id: assistantMessageID) { message in
                if message.status == .streaming {
                    message.status = .completed
                }
            }
        } catch is CancellationError {
            updateMessage(id: assistantMessageID) { message in
                if message.status == .streaming {
                    message.status = .stopped
                }
            }
        } catch let networkError as NetworkError {
            if networkError == .cancelled {
                updateMessage(id: assistantMessageID) { message in
                    if message.status == .streaming {
                        message.status = .stopped
                    }
                }
            } else {
                let errorKind = ChatErrorKind(networkError: networkError)
                updateMessage(id: assistantMessageID) { message in
                    message.status = .failed(errorKind)
                }
            }
        } catch {
            updateMessage(id: assistantMessageID) { message in
                message.status = .failed(.generic)
            }
        }
    }

    private func hydrateVerses(
        for assistantMessageID: UUID,
        references: [VerseReference]
    ) async {
        guard !references.isEmpty else {
            return
        }

        guard let translatorID = await resolveTranslatorID() else {
            return
        }

        // Fetch verified scripture strictly from bundled local SQLite using validated references.
        if let fetched = try? await quranRepository.fetchVerses(
            references: references,
            translatorID: translatorID
        ) {
            updateMessage(id: assistantMessageID) { message in
                message.hydratedVerses = fetched
            }
            return
        }

        // Fallback via `HydrateCitationsUseCase` if direct batch fetch failed unexpectedly.
        if let assistantText = messages.first(where: { $0.id == assistantMessageID })?.text,
            let hydrated = try? await hydrateCitationsUseCase.execute(
                fromAssistantText: assistantText,
                translatorID: translatorID
            )
        {
            updateMessage(id: assistantMessageID) { message in
                message.hydratedVerses = hydrated
            }
        }
    }

    private func resolveTranslatorID() async -> Int? {
        if let activeTranslatorID {
            return activeTranslatorID
        }
        guard let translator = try? await quranRepository.defaultTranslator(for: language) else {
            return nil
        }
        activeTranslatorID = translator.id
        return translator.id
    }

    private func buildRecentHistory() -> [AskConversationTurn] {
        let completedMessages = messages.filter { message in
            guard !message.text.isEmpty, !message.isCrisisGuardrail else {
                return false
            }
            switch message.status {
            case .completed, .stopped:
                return true
            case .streaming, .failed:
                return false
            }
        }

        return completedMessages.suffix(Self.maxHistoryTurns).map { message in
            AskConversationTurn(
                role: message.role == .user ? .user : .assistant,
                content: message.text
            )
        }
    }

    private func cancelActiveStream(markAsStopped: Bool) {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false

        guard markAsStopped else {
            return
        }
        if let streamingIndex = messages.lastIndex(where: { $0.status == .streaming }) {
            messages[streamingIndex].status = .stopped
        }
    }

    private func updateMessage(id: UUID, mutate: (inout ChatMessage) -> Void) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else {
            return
        }
        mutate(&messages[index])
    }

    private func mergeUniqueReferences(
        primary: [VerseReference],
        secondary: [VerseReference]
    ) -> [VerseReference] {
        var result: [VerseReference] = []
        var seen: Set<VerseReference> = []
        for reference in primary + secondary where seen.insert(reference).inserted {
            result.append(reference)
        }
        return result
    }
}
