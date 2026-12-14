import DesignSystem
import QuranCore
import SwiftUI

/// Offline sheet displaying a cited verse alongside its `±3` surrounding verses in the same surah
/// so readers can inspect full scriptural context instantaneously.
struct VerseContextSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: VerseContextViewModel
    let onBookmarksChanged: () -> Void

    init(
        viewModel: VerseContextViewModel,
        onBookmarksChanged: @escaping () -> Void = {}
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onBookmarksChanged = onBookmarksChanged
    }

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.state {
                case .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppColors.background)

                case .failed:
                    VStack {
                        StateFeedbackView(
                            kind: .error,
                            title: String(localized: "verse_context.error.title"),
                            message: String(localized: "verse_context.error.message"),
                            actionTitle: String(localized: "chat.action.retry"),
                            onAction: {
                                Task { await viewModel.load() }
                            }
                        )
                        .padding(AppSpacing.md)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppColors.background)

                case .loaded(let context):
                    contextScrollView(context: context)
                }
            }
            .navigationTitle(Text("verse_context.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "common.done")) {
                        dismiss()
                    }
                }
            }
        }
        .task {
            await viewModel.load()
        }
    }

    private func contextScrollView(context: VerseContext) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    surahHeader(context: context)

                    ForEach(context.verses) { verse in
                        let isBookmarked = viewModel.bookmarkedIdentifiers.contains(
                            verse.reference.identifier)
                        VerseCardView(
                            model: verse.makeCardModel(
                                language: viewModel.language,
                                showArabic: viewModel.showArabicText,
                                isHighlighted: verse.reference == context.target.reference,
                                isBookmarked: isBookmarked
                            ),
                            bookmarkAccessibilityLabel: String(
                                localized: isBookmarked
                                    ? "verse.action.remove_bookmark" : "verse.action.bookmark"
                            ),
                            onToggleBookmark: {
                                viewModel.toggleBookmark(for: verse.reference)
                                onBookmarksChanged()
                            }
                        )
                        .id(verse.reference.identifier)
                    }

                    if !context.target.footnotes.isEmpty {
                        footnotesSection(context.target.footnotes)
                    }
                }
                .padding(AppSpacing.md)
            }
            .background(AppColors.background)
            .onAppear {
                proxy.scrollTo(context.target.reference.identifier, anchor: .center)
            }
        }
    }

    private func surahHeader(context: VerseContext) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(context.surah.localizedName(for: viewModel.language))
                    .font(AppTypography.screenTitle)
                    .foregroundStyle(AppColors.primaryText)

                Text(
                    String(
                        format: String(localized: "verse_context.subtitle"),
                        Int64(context.surah.id),
                        Int64(context.target.reference.ayah),
                        Int64(context.surah.verseCount)
                    )
                )
                .font(AppTypography.footnote)
                .foregroundStyle(AppColors.secondaryText)
            }

            Spacer()

            Text(context.surah.nameArabic)
                .font(AppTypography.verseArabic)
                .foregroundStyle(AppColors.accent)
        }
        .padding(.bottom, AppSpacing.xs)
    }

    private func footnotesSection(_ footnotes: [VerseFootnote]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("verse_context.footnotes.title")
                .font(AppTypography.citationBadge)
                .foregroundStyle(AppColors.secondaryText)

            ForEach(footnotes, id: \.number) { note in
                Text(verbatim: "[\(note.number)] \(note.text)")
                    .font(AppTypography.footnote)
                    .foregroundStyle(AppColors.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(AppSpacing.md)
        .background(AppColors.surface, in: RoundedRectangle(cornerRadius: AppRadius.md))
    }
}
