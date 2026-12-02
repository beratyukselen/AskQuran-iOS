import SwiftUI

@main
struct AskQuranApp: App {
    @State private var container = AppDependencyContainer()

    var body: some Scene {
        WindowGroup {
            ChatHomeView(viewModel: container.makeChatHomeViewModel())
        }
    }
}
