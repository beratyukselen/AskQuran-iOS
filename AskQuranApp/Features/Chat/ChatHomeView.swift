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
                    MethodologyBannerView(text: "chat.disclaimer")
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
                PromptSuggestionChip(title: LocalizedStringKey(prompt.localizationKey)) {
                    // Connected to live chat composer in Phase 3 (PR #10).
                }
            }
        }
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
