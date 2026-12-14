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
                },
                makeLibraryViewModel: {
                    container.makeLibraryViewModel()
                },
                makeSettingsViewModel: {
                    container.makeSettingsViewModel()
                }
            )
            .environment(\.locale, activeLocale)
        }
    }

    private var activeLocale: Locale {
        switch container.preferences.languageOverride {
        case .system:
            .autoupdatingCurrent
        case .turkish:
            Locale(identifier: "tr")
        case .english:
            Locale(identifier: "en")
        }
    }
}
