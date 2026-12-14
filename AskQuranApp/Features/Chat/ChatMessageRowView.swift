import DesignSystem
import QuranCore
import SwiftUI

#if canImport(UIKit)
    import UIKit
#endif

/// Renders a single user or assistant chat message including streaming prose,
/// tappable inline citations, offline-hydrated verified verse cards, error recovery, and report action.
struct ChatMessageRowView: View {
    let message: ChatMessage
    let language: SupportedLanguage
    let showArabicText: Bool
    let bookmarkedIdentifiers: Set<String>
    let isLatestMessage: Bool
    let isConversationStreaming: Bool
    let onOpenVerseContext: (VerseReference) -> Void
    let onToggleBookmark: (VerseReference) -> Void
    let onSelectFollowUp: (String) -> Void
    let onRetry: () -> Void
    let onReport: () -> Void

    @State private var didCopyText = false

    var body: some View {
        switch message.role {
        case .user:
            userBubble
        case .assistant:
            assistantSection
        }
    }

    private var userBubble: some View {
        HStack {
            Spacer(minLength: AppSpacing.xl)

            Text(message.text)
                .font(AppTypography.body)
                .foregroundStyle(AppColors.userBubbleText)
                .textSelection(.enabled)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)
                .background(
                    AppColors.userBubble,
                    in: RoundedRectangle(cornerRadius: AppRadius.lg)
                )
        }
    }

    private var assistantSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            if message.status == .streaming && message.text.isEmpty {
                StreamingIndicatorView(statusText: String(localized: "chat.streaming.searching"))
            }

            if !message.text.isEmpty {
                Text(
                    ChatMarkdownFormatter.attributedString(
                        from: message.text,
                        isStreaming: message.status == .streaming
                    )
                )
                .font(AppTypography.body)
                .foregroundStyle(AppColors.primaryText)
                .tint(AppColors.accent)
                .lineSpacing(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(
                    \.openURL,
                    OpenURLAction { url in
                        if let reference = ChatMarkdownFormatter.verseReference(from: url) {
                            onOpenVerseContext(reference)
                            return .handled
                        }
                        return .systemAction
                    }
                )
            }

            if message.status == .streaming && !message.text.isEmpty {
                StreamingIndicatorView(statusText: String(localized: "chat.streaming.writing"))
            }

            if !message.hydratedVerses.isEmpty {
                versesSection
            }

            if message.status == .stopped {
                Text("chat.status.stopped")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }

            if case .failed(let errorKind) = message.status {
                errorFeedbackView(for: errorKind)
            }

            if shouldShowActionBar {
                actionFooter
            }

            if shouldShowFollowUps {
                followUpsSection
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var shouldShowFollowUps: Bool {
        isLatestMessage
            && !isConversationStreaming
            && !message.isCrisisGuardrail
            && message.status == .completed
            && !message.followUpSuggestions.isEmpty
    }

    private var followUpsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("chat.followups.header")
                .font(AppTypography.citationBadge)
                .foregroundStyle(AppColors.secondaryText)
                .padding(.top, AppSpacing.xs)

            ForEach(message.followUpSuggestions, id: \.self) { suggestion in
                Button {
                    onSelectFollowUp(suggestion)
                } label: {
                    HStack(spacing: AppSpacing.xs) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppColors.accent)
                            .accessibilityHidden(true)

                        Text(suggestion)
                            .font(AppTypography.footnote)
                            .foregroundStyle(AppColors.primaryText)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: AppSpacing.xs)
                    }
                    .padding(.horizontal, AppSpacing.sm)
                    .padding(.vertical, AppSpacing.xs + 2)
                    .background(AppColors.surface, in: RoundedRectangle(cornerRadius: AppRadius.md))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.md)
                            .strokeBorder(AppColors.accent.opacity(0.22), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var versesSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundStyle(AppColors.accent)
                    .accessibilityHidden(true)

                Text("chat.verses.verified_header")
                    .font(AppTypography.citationBadge)
                    .foregroundStyle(AppColors.secondaryText)
            }
            .padding(.top, AppSpacing.xxs)

            ForEach(message.hydratedVerses) { verse in
                let isBookmarked = bookmarkedIdentifiers.contains(verse.reference.identifier)
                VerseCardView(
                    model: verse.makeCardModel(
                        language: language,
                        showArabic: showArabicText,
                        isBookmarked: isBookmarked
                    ),
                    contextActionLabel: String(localized: "verse.action.view_context"),
                    bookmarkAccessibilityLabel: String(
                        localized: isBookmarked ? "verse.action.remove_bookmark" : "verse.action.bookmark"
                    ),
                    onTapContext: {
                        onOpenVerseContext(verse.reference)
                    },
                    onToggleBookmark: {
                        onToggleBookmark(verse.reference)
                    }
                )
            }
        }
    }

    private var shouldShowActionBar: Bool {
        guard !message.text.isEmpty, !message.isCrisisGuardrail else {
            return false
        }
        switch message.status {
        case .completed, .stopped:
            return true
        case .streaming, .failed:
            return false
        }
    }

    private var actionFooter: some View {
        HStack(spacing: AppSpacing.md) {
            Button {
                copyPlainAnswer()
            } label: {
                Label(
                    didCopyText
                        ? String(localized: "chat.action.copied")
                        : String(localized: "chat.action.copy"),
                    systemImage: didCopyText ? "checkmark" : "doc.on.doc"
                )
                .font(AppTypography.caption)
                .foregroundStyle(didCopyText ? AppColors.accent : AppColors.secondaryText)
            }
            .buttonStyle(.plain)

            Button(action: onReport) {
                Label(String(localized: "chat.action.report"), systemImage: "flag")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }
            .buttonStyle(.plain)

            Spacer()
        }
        .padding(.top, AppSpacing.xxs)
    }

    private func errorFeedbackView(for kind: ChatErrorKind) -> some View {
        let feedbackKind: StateFeedbackKind = (kind == .offline) ? .offline : .error
        let title: String
        let detail: String

        switch kind {
        case .offline:
            title = String(localized: "chat.error.offline.title")
            detail = String(localized: "chat.error.offline.message")
        case .rateLimited(let retryAfterSeconds):
            title = String(localized: "chat.error.rate_limit.title")
            if let seconds = retryAfterSeconds {
                detail = String(
                    format: String(localized: "chat.error.rate_limit.message_seconds"),
                    Int64(seconds)
                )
            } else {
                detail = String(localized: "chat.error.rate_limit.message")
            }
        case .server(let serverMessage):
            title = String(localized: "chat.error.generic.title")
            detail = serverMessage.isEmpty ? String(localized: "chat.error.generic.message") : serverMessage
        case .generic:
            title = String(localized: "chat.error.generic.title")
            detail = String(localized: "chat.error.generic.message")
        }

        return StateFeedbackView(
            kind: feedbackKind,
            title: title,
            message: detail,
            actionTitle: String(localized: "chat.action.retry"),
            onAction: onRetry
        )
    }

    private func copyPlainAnswer() {
        #if canImport(UIKit)
            UIPasteboard.general.string = ChatMarkdownFormatter.plainText(from: message.text)
        #endif
        didCopyText = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            didCopyText = false
        }
    }
}
