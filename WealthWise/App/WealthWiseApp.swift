import SwiftUI
import SwiftData

@main
struct WealthWiseApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var security = SecurityService()
    @StateObject private var router = AppRouter.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(security)
                .environmentObject(router)
        }
        .modelContainer(Persistence.shared)
    }
}
