import SwiftUI

@main
struct RambleBoardApp: App {
    @StateObject private var coordinator = RambleCoordinator.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(coordinator)
                .onOpenURL { url in
                    coordinator.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        coordinator.refreshSystemStatus()
                    }
                }
        }
    }
}
