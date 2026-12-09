import Testing

@testable import DesignSystem

@Suite("DesignSystem")
struct DesignSystemTests {
    @Test("Spacing scale strictly increases along a 4pt grid")
    func spacingScaleIsMonotonic() {
        #expect(AppSpacing.xxs < AppSpacing.xs)
        #expect(AppSpacing.xs < AppSpacing.sm)
        #expect(AppSpacing.sm < AppSpacing.md)
        #expect(AppSpacing.md < AppSpacing.lg)
        #expect(AppSpacing.lg < AppSpacing.xl)
        #expect(AppSpacing.md.truncatingRemainder(dividingBy: 4) == 0)
    }

    @Test("Corner radius tokens progress cleanly to pill")
    func radiusScaleIsMonotonic() {
        #expect(AppRadius.sm < AppRadius.md)
        #expect(AppRadius.md < AppRadius.lg)
        #expect(AppRadius.lg < AppRadius.pill)
    }

    @Test("VerseCardModel defaults preserve safe presentation flags")
    func verseCardModelDefaults() {
        let model = VerseCardModel(
            id: "2:188",
            surahName: "Bakara",
            referenceBadge: "2:188",
            arabicText: "وَلَا تَأْكُلُوا",
            translationText: "Do not consume one another's wealth unjustly.",
            translatorName: "Mustafa Khattab"
        )

        #expect(model.showArabic)
        #expect(!model.isHighlighted)
        #expect(!model.isBookmarked)
    }

    @Test("StateFeedbackKind maps distinct SF Symbol icons")
    func stateFeedbackIconsAreDistinct() {
        let icons = Set([
            StateFeedbackKind.empty.systemImageName,
            StateFeedbackKind.error.systemImageName,
            StateFeedbackKind.offline.systemImageName,
        ])
        #expect(icons.count == 3)
    }
}
