import CoreNetworking
import DesignSystem
import QuranCore
import SwiftUI

/// Primary chat-first screen connecting cold-start suggestions, live SSE streaming answers,
/// offline-hydrated verified verse cards, `±3` verse context inspection, and response reporting.
struct ChatHomeView: View {
    @State private var viewModel: ChatHomeViewModel
    private let makeVerseContextViewModel: (VerseReference, Bool) -> VerseContextViewModel
    private let makeReportResponseViewModel: (ReportTarget) -> ReportResponseViewModel

    init(
        viewModel: ChatHomeViewModel,
        makeVerseContextViewModel: @escaping (VerseReference, Bool) -> VerseContextViewModel,
        makeReportResponseViewModel: @escaping (ReportTarget) -> ReportResponseViewModel
    ) {
        _viewModel = State(initialValue: viewModel)
        self.makeVerseContextViewModel = makeVerseContextViewModel
        self.makeReportResponseViewModel = makeReportResponseViewModel
    }

    var body: some View {
        NavigationStack {
            conversationArea
                .background(AppColors.background)
                .navigationTitle(Text("app.title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !viewModel.messages.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                viewModel.startNewConversation()
                            } label: {
                                Image(systemName: "square.and.pencil")
                            }
                            .accessibilityLabel(Text("chat.action.new_chat"))
                        }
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
                .sheet(item: $viewModel.selectedContextReference) { reference in
                    VerseContextSheet(
                        viewModel: makeVerseContextViewModel(reference, viewModel.showArabicText)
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
                                localized: String.LocalizationValue(prompt.localizationKey)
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
                            onOpenVerseContext: { reference in
                                viewModel.openVerseContext(for: reference)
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
