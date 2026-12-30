import SwiftUI

@main
struct LoylyWatchApp: App {
    @StateObject private var controller = WorkoutController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(controller)
        }
    }
}
