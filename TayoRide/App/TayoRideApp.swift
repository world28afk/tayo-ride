import SwiftUI

@main
struct TayoRideApp: App {

    @StateObject private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(environment)
                .task { await environment.bootstrap() }
                .tint(Theme.Palette.accent)
                .preferredColorScheme(nil)
        }
    }
}
