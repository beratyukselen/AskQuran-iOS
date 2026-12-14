import DesignSystem
import QuranCore
import SwiftUI

/// Modal library sheet presenting local SwiftData conversation history and saved Quran verses.
struct LibrarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: LibraryViewModel

    let activeConversationID: UUID?
    let onSelectConversation: (UUID) -> Void
    let onDeleteConversation: (UUID) -> Void
    let onOpenVerseContext: (VerseReference) -> Void
    let onBookmarksChanged: () -> Void

    init(
        viewModel: LibraryViewModel,
        activeConversationID: UUID?,
        onSelectConversation: @escaping (UUID) -> Void,
        onDeleteConversation: @escaping (UUID) -> Void,
        onOpenVerseContext: @escaping (VerseReference) -> Void,
        onBookmarksChanged: @escaping () -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.activeConversationID = activeConversationID
        self.onSelectConversation = onSelectConversation
        self.onDeleteConversation = onDeleteConversation
        self.onOpenVerseContext = onOpenVerseContext
        self.onBookmarksChanged = onBookmarksChanged
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker(String(localized: "library.title"), selection: $viewModel.selectedSection) {
                    ForEach(LibrarySection.allCases) { section in
                        Text(LocalizedStringKey(section.localizationKey)).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)

                Divider()

                contentView
            }
            .background(AppColors.background)
            .navigationTitle(Text("library.title"))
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

    @ViewBuilder
    private var contentView: some View {
        switch viewModel.selectedSection {
        case .history:
            historyContent
        case .bookmarks:
            bookmarksContent
        }
    }

    @ViewBuilder
    private var historyContent: some View {
        if viewModel.conversations.isEmpty {
            ScrollView {
                StateFeedbackView(
                    kind: .empty,
                    title: String(localized: "history.empty.title"),
                    message: String(localized: "history.empty.message")
                )
                .padding(AppSpacing.md)
            }
        } else {
            List {
                ForEach(viewModel.conversations) { summary in
                    Button {
                        onSelectConversation(summary.id)
                        dismiss()
                    } label: {
                        HStack(alignment: .center, spacing: AppSpacing.sm) {
                            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                                Text(summary.title)
                                    .font(AppTypography.sectionTitle)
                                    .foregroundStyle(AppColors.primaryText)
                                    .lineLimit(2)

                                HStack(spacing: AppSpacing.xs) {
                                    Text(summary.updatedAt, style: .relative)
                                        .font(AppTypography.caption)
                                        .foregroundStyle(AppColors.secondaryText)

                                    if summary.id == activeConversationID {
                                        Text("history.badge.current")
                                            .font(AppTypography.citationBadge)
                                            .foregroundStyle(AppColors.accent)
                                            .padding(.horizontal, AppSpacing.xs)
                                            .padding(.vertical, 2)
                                            .background(AppColors.accentSoft, in: Capsule())
                                    }
                                }
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppColors.secondaryText)
                        }
                        .padding(.vertical, AppSpacing.xxs)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            viewModel.deleteConversation(id: summary.id)
                            onDeleteConversation(summary.id)
                        } label: {
                            Label(String(localized: "common.delete"), systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    @ViewBuilder
    private var bookmarksContent: some View {
        if viewModel.bookmarkedVerses.isEmpty {
            ScrollView {
                StateFeedbackView(
                    kind: .empty,
                    title: String(localized: "bookmarks.empty.title"),
                    message: String(localized: "bookmarks.empty.message")
                )
                .padding(AppSpacing.md)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: AppSpacing.md) {
                    ForEach(viewModel.bookmarkedVerses) { item in
                        VerseCardView(
                            model: item.verse.makeCardModel(
                                language: viewModel.preferences.effectiveLanguage,
                                showArabic: viewModel.preferences.showArabicText,
                                isBookmarked: true
                            ),
                            contextActionLabel: String(localized: "verse.action.view_context"),
                            bookmarkAccessibilityLabel: String(localized: "verse.action.remove_bookmark"),
                            onTapContext: {
                                dismiss()
                                onOpenVerseContext(item.verse.reference)
                            },
                            onToggleBookmark: {
                                viewModel.removeBookmark(reference: item.verse.reference)
                                onBookmarksChanged()
                            }
                        )
                    }
                }
                .padding(AppSpacing.md)
            }
        }
    }
}
