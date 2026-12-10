import CoreNetworking
import DesignSystem
import SwiftUI

/// Modal sheet enabling users to flag inaccurate citations, non-Quranic content,
/// or tone issues directly to `POST /functions/v1/report` (App Store compliance).
struct ReportResponseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: ReportResponseViewModel
    let onSubmitted: () -> Void

    init(
        viewModel: ReportResponseViewModel,
        onSubmitted: @escaping () -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSubmitted = onSubmitted
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(ResponseReportReason.allCases, id: \.self) { reason in
                        Button {
                            viewModel.selectedReason = reason
                        } label: {
                            HStack {
                                Text(LocalizedStringKey(reason.localizationKey))
                                    .foregroundStyle(AppColors.primaryText)
                                Spacer()
                                if viewModel.selectedReason == reason {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(AppColors.accent)
                                }
                            }
                        }
                    }
                } header: {
                    Text("report.section.reason")
                }

                Section {
                    TextField(
                        String(localized: "report.details.placeholder"),
                        text: $viewModel.detailsText,
                        axis: .vertical
                    )
                    .lineLimit(3...6)
                } header: {
                    Text("report.section.details")
                }

                if viewModel.didFail {
                    Section {
                        Text("report.error.message")
                            .font(AppTypography.footnote)
                            .foregroundStyle(AppColors.errorTint)
                    }
                }
            }
            .navigationTitle(Text("report.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.cancel")) {
                        dismiss()
                    }
                    .disabled(viewModel.isSubmitting)
                }

                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSubmitting {
                        ProgressView()
                    } else {
                        Button(String(localized: "report.action.submit")) {
                            Task {
                                let succeeded = await viewModel.submit()
                                if succeeded {
                                    onSubmitted()
                                    dismiss()
                                }
                            }
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
