import SwiftUI

/// Presentation-only model for `VerseCardView`, keeping `DesignSystem` decoupled from `QuranCore`.
public struct VerseCardModel: Hashable, Sendable, Identifiable {
    public let id: String
    public let surahName: String
    public let referenceBadge: String
    public let arabicText: String
    public let translationText: String
    public let translatorName: String
    public let showArabic: Bool
    public let isHighlighted: Bool
    public let isBookmarked: Bool

    public init(
        id: String,
        surahName: String,
        referenceBadge: String,
        arabicText: String,
        translationText: String,
        translatorName: String,
        showArabic: Bool = true,
        isHighlighted: Bool = false,
        isBookmarked: Bool = false
    ) {
        self.id = id
        self.surahName = surahName
        self.referenceBadge = referenceBadge
        self.arabicText = arabicText
        self.translationText = translationText
        self.translatorName = translatorName
        self.showArabic = showArabic
        self.isHighlighted = isHighlighted
        self.isBookmarked = isBookmarked
    }
}

/// Verified Quranic verse card supporting optional RTL Arabic text, bookmarking,
/// highlighted context mode, and tapping through to view surrounding verses (`±3`).
public struct VerseCardView: View {
    private let model: VerseCardModel
    private let contextActionLabel: String?
    private let bookmarkAccessibilityLabel: String
    private let onTapContext: (() -> Void)?
    private let onToggleBookmark: (() -> Void)?

    public init(
        model: VerseCardModel,
        contextActionLabel: String? = nil,
        bookmarkAccessibilityLabel: String = "Bookmark",
        onTapContext: (() -> Void)? = nil,
        onToggleBookmark: (() -> Void)? = nil
    ) {
        self.model = model
        self.contextActionLabel = contextActionLabel
        self.bookmarkAccessibilityLabel = bookmarkAccessibilityLabel
        self.onTapContext = onTapContext
        self.onToggleBookmark = onToggleBookmark
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            headerRow

            if model.showArabic && !model.arabicText.isEmpty {
                Text(model.arabicText)
                    .font(AppTypography.verseArabic)
                    .foregroundStyle(AppColors.primaryText)
                    .multilineTextAlignment(.trailing)
                    .lineSpacing(8)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .environment(\.layoutDirection, .rightToLeft)
                    .textSelection(.enabled)
            }

            Text(model.translationText)
                .font(AppTypography.verseBody)
                .foregroundStyle(AppColors.primaryText)
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

            footerRow
        }
        .padding(AppSpacing.md)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: AppRadius.lg))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.lg)
                .strokeBorder(borderColor, lineWidth: model.isHighlighted ? 1.5 : 0.75)
        )
    }

    private var headerRow: some View {
        HStack(spacing: AppSpacing.xs) {
            Text(model.surahName)
                .font(AppTypography.sectionTitle)
                .foregroundStyle(AppColors.primaryText)

            Text(model.referenceBadge)
                .font(AppTypography.citationBadge)
                .foregroundStyle(AppColors.accent)
                .padding(.horizontal, AppSpacing.xs)
                .padding(.vertical, AppSpacing.xxs)
                .background(AppColors.accentSoft, in: Capsule())

            Spacer(minLength: AppSpacing.xs)

            if let onToggleBookmark {
                Button(action: onToggleBookmark) {
                    Image(systemName: model.isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(
                            model.isBookmarked ? AppColors.secondaryAccent : AppColors.secondaryText
                        )
                        .frame(minWidth: 32, minHeight: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(bookmarkAccessibilityLabel)
            }
        }
    }

    private var footerRow: some View {
        HStack(spacing: AppSpacing.xs) {
            Text(model.translatorName)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.secondaryText)
                .lineLimit(1)

            Spacer(minLength: AppSpacing.xs)

            if let onTapContext, let contextActionLabel {
                Button(action: onTapContext) {
                    HStack(spacing: AppSpacing.xxs) {
                        Text(contextActionLabel)
                            .font(AppTypography.citationBadge)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(AppColors.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, AppSpacing.xxs)
    }

    private var cardBackground: Color {
        model.isHighlighted ? AppColors.accentSoft : AppColors.surface
    }

    private var borderColor: Color {
        model.isHighlighted ? AppColors.accent : AppColors.separator.opacity(0.4)
    }
}

#Preview("Light & Dark Verse Cards") {
    ScrollView {
        VStack(spacing: AppSpacing.md) {
            VerseCardView(
                model: VerseCardModel(
                    id: "2:188",
                    surahName: "Bakara",
                    referenceBadge: "2:188",
                    arabicText: "وَلَا تَأْكُلُوا أَمْوَالَكُمْ بَيْنَكُمْ بِالْبَاطِلِ",
                    translationText:
                        "Birbirinizin mallarını haksız şekilde yemeyin. Günah olduğunu bildiğiniz halde, başkasının bir kısım mallarına haksız yere el koymak için yargıçlara başvurmayın.",
                    translatorName: "Erhan Aktaş",
                    isBookmarked: true
                ),
                contextActionLabel: "Bağlamı Gör (±3)",
                onTapContext: {},
                onToggleBookmark: {}
            )

            VerseCardView(
                model: VerseCardModel(
                    id: "70:5",
                    surahName: "Al-Ma'arij",
                    referenceBadge: "70:5",
                    arabicText: "فَاصْبِرْ صَبْرًا جَمِيلًا",
                    translationText: "So endure with beautiful patience.",
                    translatorName: "Mustafa Khattab",
                    isHighlighted: true
                )
            )
        }
        .padding(AppSpacing.md)
    }
    .background(AppColors.background)
}
