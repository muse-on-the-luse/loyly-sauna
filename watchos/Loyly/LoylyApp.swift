import SwiftUI

/// Minimal iPhone companion. The watch app does everything; this app only
/// explains it. No accounts, no network, no analytics, no HealthKit access
/// on the phone — workouts are saved by the watch to the user's own Health
/// store and never leave their devices through this app.
@main
struct LoylyApp: App {
    var body: some Scene {
        WindowGroup {
            CompanionView()
        }
    }
}
