import SwiftUI

@main
struct YDashApp: App {
    @StateObject private var bluetooth = BLEManager()
    @StateObject private var castCoordinator = CastCoordinator()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(bluetooth)
                .environmentObject(castCoordinator)
        }
    }
}
