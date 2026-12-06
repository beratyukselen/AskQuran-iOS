import Testing

@testable import DesignSystem

@Suite("DesignTokens")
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
}
