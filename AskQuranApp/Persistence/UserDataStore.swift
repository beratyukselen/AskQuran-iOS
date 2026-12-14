import Foundation
import QuranCore
import SwiftData

/// Lightweight, `Sendable` summary of a saved conversation for the History list.
struct ConversationSummary: Identifiable, Hashable, Sendable {
    let id: UUID
    let title: String
    let language: SupportedLanguage
    let messageCount: Int
    let updatedAt: Date
}

/// Lightweight, `Sendable` record of a bookmarked verse reference.
struct SavedBookmark: Identifiable, Hashable, Sendable {
    var id: String { reference.identifier }
    let reference: VerseReference
    let createdAt: Date
}

/// Protocol boundary for local user persistence (chat history & bookmarked verses),
/// isolating ViewModels from SwiftData internals for deterministic in-memory testing.
@MainActor
protocol UserDataStoreProtocol: AnyObject {
    func fetchConversations() throws -> [ConversationSummary]
    func fetchMessages(conversationID: UUID) throws -> [ChatMessage]
    func saveConversation(
        id: UUID,
        title: String,
        language: SupportedLanguage,
        messages: [ChatMessage]
    ) throws
    func deleteConversation(id: UUID) throws
    func deleteAllConversations() throws

    func fetchBookmarks() throws -> [SavedBookmark]
    func bookmarkedIdentifiers() throws -> Set<String>
    @discardableResult
    func toggleBookmark(reference: VerseReference) throws -> Bool
    func deleteAllBookmarks() throws
}

/// SwiftData-backed implementation of `UserDataStoreProtocol`.
@MainActor
final class SwiftDataUserDataStore: UserDataStoreProtocol {
    let modelContainer: ModelContainer
    private let context: ModelContext

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        self.context = modelContainer.mainContext
    }

    /// Creates the AskQuran SwiftData schema container (on-disk in production, in-memory for tests/previews).
    static func makeModelContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([
            StoredConversation.self,
            StoredMessage.self,
            StoredBookmark.self,
        ])
        let configuration = ModelConfiguration(
            "AskQuranUserData",
            schema: schema,
            isStoredInMemoryOnly: inMemory
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    func fetchConversations() throws -> [ConversationSummary] {
        let descriptor = FetchDescriptor<StoredConversation>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        let records = try context.fetch(descriptor)
        return records.map { record in
            ConversationSummary(
                id: record.id,
                title: record.title,
                language: SupportedLanguage(rawValue: record.languageCode) ?? .turkish,
                messageCount: record.messages.count,
                updatedAt: record.updatedAt
            )
        }
    }

    func fetchMessages(conversationID: UUID) throws -> [ChatMessage] {
        let predicate = #Predicate<StoredConversation> { $0.id == conversationID }
        var descriptor = FetchDescriptor<StoredConversation>(predicate: predicate)
        descriptor.fetchLimit = 1

        guard let conversation = try context.fetch(descriptor).first else {
            return []
        }

        let sorted = conversation.messages.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.createdAt < rhs.createdAt
        }

        return sorted.map { stored in
            let role: ChatMessageRole = stored.roleRaw == "user" ? .user : .assistant
            let status: ChatMessageStatus =
                switch stored.statusRaw {
                case "stopped":
                    .stopped
                case "failed":
                    .failed(.generic)
                default:
                    .completed
                }

            return ChatMessage(
                id: stored.id,
                role: role,
                text: stored.text,
                citedReferences: stored.citedIdentifiers.compactMap { VerseReference(identifier: $0) },
                hydratedVerses: [],
                status: status,
                isCrisisGuardrail: stored.isCrisisGuardrail,
                wasCached: stored.wasCached,
                createdAt: stored.createdAt
            )
        }
    }

    func saveConversation(
        id: UUID,
        title: String,
        language: SupportedLanguage,
        messages: [ChatMessage]
    ) throws {
        guard !messages.isEmpty else {
            return
        }

        let now = Date()
        let predicate = #Predicate<StoredConversation> { $0.id == id }
        var descriptor = FetchDescriptor<StoredConversation>(predicate: predicate)
        descriptor.fetchLimit = 1

        let conversation: StoredConversation
        if let existing = try context.fetch(descriptor).first {
            conversation = existing
            conversation.title = title
            conversation.languageCode = language.rawValue
            conversation.updatedAt = now
        } else {
            let created = StoredConversation(
                id: id,
                title: title,
                languageCode: language.rawValue,
                createdAt: now,
                updatedAt: now
            )
            context.insert(created)
            conversation = created
        }

        // Update existing StoredMessage records in place to avoid delete+reinsert
        // collisions on `@Attribute(.unique) var id: UUID` within the same save transaction.
        var existingByID: [UUID: StoredMessage] = [:]
        for stored in conversation.messages {
            existingByID[stored.id] = stored
        }

        let incomingIDs = Set(messages.map(\.id))
        let staleMessages = conversation.messages.filter { !incomingIDs.contains($0.id) }
        for stale in staleMessages {
            context.delete(stale)
        }
        conversation.messages.removeAll { !incomingIDs.contains($0.id) }

        for (index, message) in messages.enumerated() {
            let roleRaw = message.role == .user ? "user" : "assistant"
            let citedIDs = message.citedReferences.map(\.identifier)
            let statusRaw: String =
                switch message.status {
                case .completed, .streaming:
                    "completed"
                case .stopped:
                    "stopped"
                case .failed:
                    "failed"
                }

            if let existingMessage = existingByID[message.id] {
                existingMessage.roleRaw = roleRaw
                existingMessage.text = message.text
                existingMessage.citedIdentifiers = citedIDs
                existingMessage.statusRaw = statusRaw
                existingMessage.isCrisisGuardrail = message.isCrisisGuardrail
                existingMessage.wasCached = message.wasCached
                existingMessage.sortOrder = index
            } else {
                let stored = StoredMessage(
                    id: message.id,
                    roleRaw: roleRaw,
                    text: message.text,
                    citedIdentifiers: citedIDs,
                    statusRaw: statusRaw,
                    isCrisisGuardrail: message.isCrisisGuardrail,
                    wasCached: message.wasCached,
                    sortOrder: index,
                    createdAt: message.createdAt,
                    conversation: conversation
                )
                context.insert(stored)
                conversation.messages.append(stored)
            }
        }

        try context.save()
    }

    func deleteConversation(id: UUID) throws {
        let predicate = #Predicate<StoredConversation> { $0.id == id }
        let matches = try context.fetch(FetchDescriptor<StoredConversation>(predicate: predicate))
        for item in matches {
            context.delete(item)
        }
        try context.save()
    }

    func deleteAllConversations() throws {
        let all = try context.fetch(FetchDescriptor<StoredConversation>())
        for item in all {
            context.delete(item)
        }
        try context.save()
    }

    func fetchBookmarks() throws -> [SavedBookmark] {
        let descriptor = FetchDescriptor<StoredBookmark>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let records = try context.fetch(descriptor)
        return records.compactMap { record in
            guard let reference = VerseReference(surah: record.surahID, ayah: record.ayahNumber) else {
                return nil
            }
            return SavedBookmark(reference: reference, createdAt: record.createdAt)
        }
    }

    func bookmarkedIdentifiers() throws -> Set<String> {
        let records = try context.fetch(FetchDescriptor<StoredBookmark>())
        return Set(records.map(\.referenceIdentifier))
    }

    @discardableResult
    func toggleBookmark(reference: VerseReference) throws -> Bool {
        let identifier = reference.identifier
        let predicate = #Predicate<StoredBookmark> { $0.referenceIdentifier == identifier }
        var descriptor = FetchDescriptor<StoredBookmark>(predicate: predicate)
        descriptor.fetchLimit = 1

        if let existing = try context.fetch(descriptor).first {
            context.delete(existing)
            try context.save()
            return false
        }

        let created = StoredBookmark(
            referenceIdentifier: identifier,
            surahID: reference.surah,
            ayahNumber: reference.ayah
        )
        context.insert(created)
        try context.save()
        return true
    }

    func deleteAllBookmarks() throws {
        let all = try context.fetch(FetchDescriptor<StoredBookmark>())
        for item in all {
            context.delete(item)
        }
        try context.save()
    }
}
