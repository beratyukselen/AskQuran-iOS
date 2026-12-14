import Foundation
import SwiftData

/// Persisted conversation thread stored locally via SwiftData.
@Model
final class StoredConversation {
    @Attribute(.unique) var id: UUID
    var title: String
    var languageCode: String
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \StoredMessage.conversation)
    var messages: [StoredMessage] = []

    init(
        id: UUID = UUID(),
        title: String,
        languageCode: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.languageCode = languageCode
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Persisted chat message storing prose and canonical `surah:ayah` citation identifiers.
/// Verified scripture text is always hydrated fresh from the bundled `quran.sqlite` corpus.
@Model
final class StoredMessage {
    @Attribute(.unique) var id: UUID
    var roleRaw: String
    var text: String
    /// Comma-separated canonical `"surah:ayah"` IDs (stored as plain `TEXT` to avoid
    /// CoreData `Array<String>` transformable materialization faults).
    var citedIdentifiersCSV: String
    var statusRaw: String
    var isCrisisGuardrail: Bool
    var wasCached: Bool
    var sortOrder: Int
    var createdAt: Date
    var conversation: StoredConversation?

    var citedIdentifiers: [String] {
        get {
            guard !citedIdentifiersCSV.isEmpty else {
                return []
            }
            return citedIdentifiersCSV.split(separator: ",").map(String.init)
        }
        set {
            citedIdentifiersCSV = newValue.joined(separator: ",")
        }
    }

    init(
        id: UUID,
        roleRaw: String,
        text: String,
        citedIdentifiers: [String],
        statusRaw: String,
        isCrisisGuardrail: Bool,
        wasCached: Bool,
        sortOrder: Int,
        createdAt: Date,
        conversation: StoredConversation? = nil
    ) {
        self.id = id
        self.roleRaw = roleRaw
        self.text = text
        self.citedIdentifiersCSV = citedIdentifiers.joined(separator: ",")
        self.statusRaw = statusRaw
        self.isCrisisGuardrail = isCrisisGuardrail
        self.wasCached = wasCached
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.conversation = conversation
    }
}

/// Persisted user bookmark referencing a canonical Quranic verse (`surah:ayah`).
@Model
final class StoredBookmark {
    @Attribute(.unique) var referenceIdentifier: String
    var surahID: Int
    var ayahNumber: Int
    var createdAt: Date

    init(
        referenceIdentifier: String,
        surahID: Int,
        ayahNumber: Int,
        createdAt: Date = Date()
    ) {
        self.referenceIdentifier = referenceIdentifier
        self.surahID = surahID
        self.ayahNumber = ayahNumber
        self.createdAt = createdAt
    }
}
