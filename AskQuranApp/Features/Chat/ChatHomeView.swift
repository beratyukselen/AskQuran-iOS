import CoreNetworking
import DesignSystem
import QuranCore
import SwiftUI

/// Primary chat-first screen connecting cold-start suggestions, live SSE streaming answers,
/// offline-hydrated verified verse cards, SwiftData history/bookmarks library, settings,
/// `±3` verse context inspection, and response reporting.
struct ChatHomeView: View {
    @Environment(\.locale) private var locale
    @State private var viewModel: ChatHomeViewModel
    @State private var isShowingLibrary = false
    @State private var isShowingSettings = false

    private let makeVerseContextViewModel: (VerseReference, Bool) -> VerseContextViewModel
    private let makeReportResponseViewModel: (ReportTarget) -> ReportResponseViewModel
    private let makeLibraryViewModel: () -> LibraryViewModel
    private let makeSettingsViewModel: () -> SettingsViewModel

    init(
        viewModel: ChatHomeViewModel,
        makeVerseContextViewModel: @escaping (VerseReference, Bool) -> VerseContextViewModel,
        makeReportResponseViewModel: @escaping (ReportTarget) -> ReportResponseViewModel,
        makeLibraryViewModel: @escaping () -> LibraryViewModel,
        makeSettingsViewModel: @escaping () -> SettingsViewModel
    ) {
        _viewModel = State(initialValue: viewModel)
        self.makeVerseContextViewModel = makeVerseContextViewModel
        self.makeReportResponseViewModel = makeReportResponseViewModel
        self.makeLibraryViewModel = makeLibraryViewModel
        self.makeSettingsViewModel = makeSettingsViewModel
    }

    var body: some View {
        NavigationStack {
            conversationArea
                .background(AppColors.background)
                .navigationTitle(Text("app.title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            isShowingLibrary = true
                        } label: {
                            Image(systemName: "books.vertical")
                        }
                        .accessibilityLabel(Text("library.open_button"))
                    }

                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if !viewModel.messages.isEmpty {
                            Button {
                                viewModel.startNewConversation()
                            } label: {
                                Image(systemName: "square.and.pencil")
                            }
                            .accessibilityLabel(Text("chat.action.new_chat"))
                        }

                        Button {
                            isShowingSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .accessibilityLabel(Text("settings.open_button"))
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    ChatComposerView(
                        text: $viewModel.draftText,
                        isStreaming: viewModel.isStreaming,
                        canSend: viewModel.canSendDraft,
                        onSend: {
                            viewModel.sendDraft()
                        },
                        onStop: {
                            viewModel.stopStreaming()
                        }
                    )
                }
                .sheet(isPresented: $isShowingLibrary) {
                    LibrarySheet(
                        viewModel: makeLibraryViewModel(),
                        activeConversationID: viewModel.activeConversationID,
                        onSelectConversation: { conversationID in
                            Task { await viewModel.loadConversation(id: conversationID) }
                        },
                        onDeleteConversation: { deletedID in
                            viewModel.handleConversationDeleted(id: deletedID)
                        },
                        onOpenVerseContext: { reference in
                            viewModel.openVerseContext(for: reference)
                        },
                        onBookmarksChanged: {
                            viewModel.refreshBookmarks()
                        }
                    )
                }
                .sheet(isPresented: $isShowingSettings) {
                    SettingsSheet(
                        viewModel: makeSettingsViewModel(),
                        onPreferencesChanged: {
                            Task { await viewModel.handlePreferencesChanged() }
                        },
                        onHistoryCleared: {
                            viewModel.handleAllConversationsCleared()
                        },
                        onBookmarksCleared: {
                            viewModel.refreshBookmarks()
                        }
                    )
                }
                .sheet(item: $viewModel.selectedContextReference) { reference in
                    VerseContextSheet(
                        viewModel: makeVerseContextViewModel(reference, viewModel.showArabicText),
                        onBookmarksChanged: {
                            viewModel.refreshBookmarks()
                        }
                    )
                }
                .sheet(item: $viewModel.reportingTarget) { target in
                    ReportResponseSheet(
                        viewModel: makeReportResponseViewModel(target),
                        onSubmitted: {
                            viewModel.handleReportSubmitted()
                        }
                    )
                }
        }
    }

    @ViewBuilder
    private var conversationArea: some View {
        if viewModel.messages.isEmpty {
            emptyLandingView
        } else {
            activeConversationScrollView
        }
    }

    private var emptyLandingView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("chat.empty.title")
                        .font(AppTypography.screenTitle)
                        .foregroundStyle(AppColors.primaryText)

                    Text("chat.empty.subtitle")
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.secondaryText)
                }
                .padding(.top, AppSpacing.md)

                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    ForEach(viewModel.suggestedPrompts) { prompt in
                        PromptSuggestionChip(title: LocalizedStringKey(prompt.localizationKey)) {
                            let localizedQuestion = String(
                                localized: String.LocalizationValue(prompt.localizationKey),
                                locale: locale
                            )
                            viewModel.sendQuestion(localizedQuestion)
                        }
                    }
                }

                MethodologyBannerView(text: "chat.disclaimer")
            }
            .padding(AppSpacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var activeConversationScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: AppSpacing.lg) {
                    if viewModel.showReportConfirmationBanner {
                        reportConfirmationBanner
                    }

                    ForEach(viewModel.messages) { message in
                        ChatMessageRowView(
                            message: message,
                            language: viewModel.language,
                            showArabicText: viewModel.showArabicText,
                            bookmarkedIdentifiers: viewModel.bookmarkedIdentifiers,
                            isLatestMessage: message.id == viewModel.messages.last?.id,
                            isConversationStreaming: viewModel.isStreaming,
                            onOpenVerseContext: { reference in
                                viewModel.openVerseContext(for: reference)
                            },
                            onToggleBookmark: { reference in
                                viewModel.toggleBookmark(for: reference)
                            },
                            onSelectFollowUp: { suggestion in
                                viewModel.sendQuestion(suggestion)
                            },
                            onRetry: {
                                viewModel.retryMessage(id: message.id)
                            },
                            onReport: {
                                viewModel.openReportSheet(for: message)
                            }
                        )
                        .id(message.id)
                    }

                    MethodologyBannerView(text: "chat.disclaimer")
                        .padding(.top, AppSpacing.xs)

                    Color.clear
                        .frame(height: AppSpacing.xs)
                        .id("chat-bottom-anchor")
                }
                .padding(AppSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.messages.last?.text.count ?? 0) { _, _ in
                if viewModel.isStreaming {
                    proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private var reportConfirmationBanner: some View {
        HStack(spacing: AppSpacing.xs) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(AppColors.accent)
            Text("report.confirmation.banner")
                .font(AppTypography.footnote)
                .foregroundStyle(AppColors.primaryText)
            Spacer()
            Button {
                viewModel.showReportConfirmationBanner = false
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColors.secondaryText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("common.dismiss"))
        }
        .padding(AppSpacing.sm)
        .background(AppColors.accentSoft, in: RoundedRectangle(cornerRadius: AppRadius.md))
    }
}
