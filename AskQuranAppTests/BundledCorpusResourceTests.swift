import Foundation
import Testing

@Suite("BundledQuranCorpus")
struct BundledCorpusResourceTests {
    @Test("Ships verified quran.sqlite inside the AskQuranApp bundle")
    func shipsBundledSQLiteDatabase() throws {
        let databaseURL = try #require(
            Bundle.main.url(forResource: "quran", withExtension: "sqlite")
        )
        let attributes = try FileManager.default.attributesOfItem(atPath: databaseURL.path)
        let fileSize = try #require(attributes[.size] as? NSNumber)

        #expect(fileSize.int64Value > 1_000_000)
    }
}
