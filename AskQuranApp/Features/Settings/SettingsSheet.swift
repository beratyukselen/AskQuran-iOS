import DesignSystem
import QuranCore
import SwiftUI

/// Modal Settings sheet for reading preferences, language selection, single curated
/// translation credit, local data management, and neutral methodology / corpus attribution.
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: SettingsViewModel
    @State private var showClearHistoryConfirmation = false
    @State private var showClearBookmarksConfirmation = false

    let onPreferencesChanged: () -> Void
    let onHistoryCleared: () -> Void
    let onBookmarksCleared: () -> Void

    init(
        viewModel: SettingsViewModel,
        onPreferencesChanged: @escaping () -> Void,
        onHistoryCleared: @escaping () -> Void,
        onBookmarksCleared: @escaping () -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onPreferencesChanged = onPreferencesChanged
        self.onHistoryCleared = onHistoryCleared
        self.onBookmarksCleared = onBookmarksCleared
    }

    var body: some View {
        NavigationStack {
            Form {
                readingSection
                dataSection
                methodologySection
                aboutSection
            }
            .navigationTitle(Text("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "common.done")) {
                        dismiss()
                    }
                }
            }
            .confirmationDialog(
                String(localized: "settings.clear_history.confirm_title"),
                isPresented: $showClearHistoryConfirmation,
                titleVisibility: .visible
            ) {
                Button(String(localized: "settings.clear_history.action"), role: .destructive) {
                    viewModel.clearAllConversations()
                    onHistoryCleared()
                }
                Button(String(localized: "common.cancel"), role: .cancel) {}
            } message: {
                Text("settings.clear_history.confirm_message")
            }
            .confirmationDialog(
                String(localized: "settings.clear_bookmarks.confirm_title"),
                isPresented: $showClearBookmarksConfirmation,
                titleVisibility: .visible
            ) {
                Button(String(localized: "settings.clear_bookmarks.action"), role: .destructive) {
                    viewModel.clearAllBookmarks()
                    onBookmarksCleared()
                }
                Button(String(localized: "common.cancel"), role: .cancel) {}
            } message: {
                Text("settings.clear_bookmarks.confirm_message")
            }
        }
        .task {
            await viewModel.load()
        }
    }

    private var readingSection: some View {
        Section {
            Picker(
                String(localized: "settings.language.label"),
                selection: Binding(
                    get: { viewModel.preferences.languageOverride },
                    set: { newValue in
                        viewModel.preferences.languageOverride = newValue
                        onPreferencesChanged()
                        Task { await viewModel.refreshTranslatorAndMetadata() }
                    }
                )
            ) {
                ForEach(AppLanguagePreference.allCases) { option in
                    Text(LocalizedStringKey(option.localizationKey)).tag(option)
                }
            }

            Toggle(
                String(localized: "settings.show_arabic.label"),
                isOn: Binding(
                    get: { viewModel.preferences.showArabicText },
                    set: { newValue in
                        viewModel.preferences.showArabicText = newValue
                        onPreferencesChanged()
                    }
                )
            )
            .tint(AppColors.accent)

            if let translator = viewModel.activeTranslator {
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    HStack {
                        Text("settings.translation.label")
                            .foregroundStyle(AppColors.primaryText)
                        Spacer()
                        Text(translator.name)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                    if !translator.description.isEmpty {
                        Text(translator.description)
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }
            }
        } header: {
            Text("settings.section.reading")
        } footer: {
            Text("settings.section.reading_footer")
        }
    }

    private var dataSection: some View {
        Section {
            Button(role: .destructive) {
                showClearHistoryConfirmation = true
            } label: {
                HStack {
                    Text("settings.clear_history.button")
                    Spacer()
                    Text(verbatim: "\(viewModel.conversationCount)")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
            .disabled(viewModel.conversationCount == 0)

            Button(role: .destructive) {
                showClearBookmarksConfirmation = true
            } label: {
                HStack {
                    Text("settings.clear_bookmarks.button")
                    Spacer()
                    Text(verbatim: "\(viewModel.bookmarkCount)")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
            .disabled(viewModel.bookmarkCount == 0)
        } header: {
            Text("settings.section.data")
        }
    }

    private var methodologySection: some View {
        Section {
            Text("chat.disclaimer")
                .font(AppTypography.footnote)
                .foregroundStyle(AppColors.secondaryText)
                .padding(.vertical, AppSpacing.xxs)
        } header: {
            Text("settings.section.methodology")
        }
    }

    private var aboutSection: some View {
        Section {
            if let metadata = viewModel.corpusMetadata {
                LabeledContent(String(localized: "settings.about.corpus")) {
                    Text(
                        String(
                            format: String(localized: "settings.about.corpus_counts"),
                            Int64(metadata.surahCount),
                            Int64(metadata.verseCount)
                        )
                    )
                }

                if let sourceURL = URL(string: metadata.sourceURL) {
                    Link(destination: sourceURL) {
                        HStack {
                            Text("settings.about.source")
                                .foregroundStyle(AppColors.primaryText)
                            Spacer()
                            Text(verbatim: "\(metadata.sourceName) (\(metadata.license))")
                                .font(AppTypography.caption)
                                .foregroundStyle(AppColors.accent)
                            Image(systemName: "arrow.up.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppColors.accent)
                        }
                    }
                }
            }

            LabeledContent(String(localized: "settings.about.version")) {
                Text(verbatim: appVersionString)
            }
        } header: {
            Text("settings.section.about")
        }
    }

    private var appVersionString: String {
        let shortVersion =
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let buildNumber =
            Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(shortVersion) (\(buildNumber))"
    }
}
