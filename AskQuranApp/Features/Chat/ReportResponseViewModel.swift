import CoreNetworking
import Foundation
import Observation

/// Presentation model for `ReportResponseSheet` (App Store AI content-flagging compliance).
@Observable
@MainActor
final class ReportResponseViewModel {
    let target: ReportTarget
    private let apiClient: any AskQuranAPIClientProtocol

    var selectedReason: ResponseReportReason = .inaccurateCitation
    var detailsText: String = ""
    private(set) var isSubmitting: Bool = false
    private(set) var didFail: Bool = false

    init(
        target: ReportTarget,
        apiClient: any AskQuranAPIClientProtocol
    ) {
        self.target = target
        self.apiClient = apiClient
    }

    /// Submits the user's report to `POST /functions/v1/report` and returns `true` on success.
    func submit() async -> Bool {
        guard !isSubmitting else {
            return false
        }

        isSubmitting = true
        didFail = false
        defer { isSubmitting = false }

        let trimmedDetails = detailsText.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = ResponseReportPayload(
            language: target.language.rawValue,
            question: target.question,
            answer: target.answer,
            citedReferences: target.citedReferences.map(\.identifier),
            reason: selectedReason,
            details: trimmedDetails.isEmpty ? nil : trimmedDetails
        )

        do {
            try await apiClient.submitReport(payload)
            return true
        } catch {
            didFail = true
            return false
        }
    }
}
