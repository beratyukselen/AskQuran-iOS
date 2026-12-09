import SwiftUI

/// Unobtrusive banner explaining the neutral, verse-only study methodology.
public struct MethodologyBannerView: View {
    private let text: LocalizedStringKey

    public init(text: LocalizedStringKey) {
        self.text = text
    }

    public var body: some View {
        HStack(alignment: .top, spacing: AppSpacing.xs) {
            Image(systemName: "info.circle")
                .font(.footnote.weight(.medium))
                .foregroundStyle(AppColors.accent)
                .padding(.top, 2)
                .accessibilityHidden(true)

            Text(text)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(AppSpacing.md)
        .background(AppColors.elevatedSurface, in: RoundedRectangle(cornerRadius: AppRadius.sm))
    }
}
