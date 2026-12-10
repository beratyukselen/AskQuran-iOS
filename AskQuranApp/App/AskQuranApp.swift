import SwiftUI

@main
struct AskQuranApp: App {
    @State private var container = AppDependencyContainer()

    var body: some Scene {
        WindowGroup {
            ChatHomeView(
                viewModel: container.makeChatHomeViewModel(),
                makeVerseContextViewModel: { reference, showArabic in
                    container.makeVerseContextViewModel(for: reference, showArabicText: showArabic)
                },
                makeReportResponseViewModel: { target in
                    container.makeReportResponseViewModel(for: target)
                }
            )
        }
    }
}
