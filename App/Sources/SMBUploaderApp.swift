import SwiftUI

@main
struct SMBUploaderApp: App {
    @StateObject private var viewModel = AppViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainView(viewModel: viewModel)
                .onAppear {
                    viewModel.handleAppDidBecomeActive()
                }
                .onOpenURL { url in
                    viewModel.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .active {
                        viewModel.handleAppDidBecomeActive()
                    }
                }
        }
    }
}
