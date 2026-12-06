import DesignSystem
import SwiftUI

struct ChatHomeView: View {
    @State private var viewModel: ChatHomeViewModel

    init(viewModel: ChatHomeViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    headerSection
                    suggestionsSection
                    disclaimerCard
                }
                .padding(AppSpacing.md)
            }
            .background(AppColors.background)
            .navigationTitle(Text("app.title"))
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("chat.empty.title")
                .font(AppTypography.screenTitle)
                .foregroundStyle(AppColors.primaryText)

            Text("chat.empty.subtitle")
                .font(AppTypography.body)
                .foregroundStyle(AppColors.secondaryText)
        }
        .padding(.top, AppSpacing.md)
    }

    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            ForEach(viewModel.suggestedPrompts) { prompt in
                HStack(spacing: AppSpacing.sm) {
                    Image(systemName: "book.pages")
                        .foregroundStyle(AppColors.accent)
                        .accessibilityHidden(true)

                    Text(LocalizedStringKey(prompt.localizationKey))
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.primaryText)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 0)
                }
                .padding(AppSpacing.md)
                .background(AppColors.surface, in: RoundedRectangle(cornerRadius: AppRadius.md))
            }
        }
    }

    private var disclaimerCard: some View {
        Text("chat.disclaimer")
            .font(AppTypography.caption)
            .foregroundStyle(AppColors.secondaryText)
            .padding(AppSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.elevatedSurface, in: RoundedRectangle(cornerRadius: AppRadius.sm))
    }
}

#Preview("English") {
    ChatHomeView(viewModel: ChatHomeViewModel(language: .english))
        .environment(\.locale, Locale(identifier: "en"))
}

#Preview("Turkish") {
    ChatHomeView(viewModel: ChatHomeViewModel(language: .turkish))
        .environment(\.locale, Locale(identifier: "tr"))
}
