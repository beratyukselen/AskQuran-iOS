import SwiftUI

/// Tactile cold-start prompt card used on the empty chat home screen.
public struct PromptSuggestionChip: View {
    private let iconName: String
    private let title: LocalizedStringKey
    private let action: () -> Void

    public init(
        iconName: String = "book.pages",
        title: LocalizedStringKey,
        action: @escaping () -> Void
    ) {
        self.iconName = iconName
        self.title = title
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: iconName)
                    .font(.body.weight(.medium))
                    .foregroundStyle(AppColors.accent)
                    .frame(width: 24)
                    .accessibilityHidden(true)

                Text(title)
                    .font(AppTypography.body)
                    .foregroundStyle(AppColors.primaryText)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 0)

                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColors.secondaryText)
                    .accessibilityHidden(true)
            }
            .padding(AppSpacing.md)
            .background(AppColors.surface, in: RoundedRectangle(cornerRadius: AppRadius.md))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.md)
                    .strokeBorder(AppColors.separator.opacity(0.35), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }
}
