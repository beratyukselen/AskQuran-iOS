import SwiftUI

/// Visual style variants for `StateFeedbackView`.
public enum StateFeedbackKind: Sendable, Equatable {
    case empty
    case error
    case offline

    public var systemImageName: String {
        switch self {
        case .empty:
            "text.book.closed"
        case .error:
            "exclamationmark.triangle"
        case .offline:
            "wifi.slash"
        }
    }
}

/// Reusable empty, offline, or recoverable error state view with optional retry button.
public struct StateFeedbackView: View {
    private let kind: StateFeedbackKind
    private let title: String
    private let message: String
    private let actionTitle: String?
    private let onAction: (() -> Void)?

    public init(
        kind: StateFeedbackKind,
        title: String,
        message: String,
        actionTitle: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.kind = kind
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(systemName: kind.systemImageName)
                .font(.title2.weight(.medium))
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)

            Text(title)
                .font(AppTypography.sectionTitle)
                .foregroundStyle(AppColors.primaryText)
                .multilineTextAlignment(.center)

            Text(message)
                .font(AppTypography.footnote)
                .foregroundStyle(AppColors.secondaryText)
                .multilineTextAlignment(.center)

            if let actionTitle, let onAction {
                Button(actionTitle, action: onAction)
                    .font(AppTypography.citationBadge)
                    .foregroundStyle(AppColors.userBubbleText)
                    .padding(.horizontal, AppSpacing.md)
                    .padding(.vertical, AppSpacing.xs)
                    .background(AppColors.accent, in: Capsule())
                    .padding(.top, AppSpacing.xxs)
            }
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity)
        .background(backgroundColor, in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    private var iconColor: Color {
        switch kind {
        case .empty:
            AppColors.accent
        case .error:
            AppColors.errorTint
        case .offline:
            AppColors.secondaryAccent
        }
    }

    private var backgroundColor: Color {
        switch kind {
        case .empty, .offline:
            AppColors.surface
        case .error:
            AppColors.errorBackground
        }
    }
}
