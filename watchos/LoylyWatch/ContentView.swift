import SwiftUI
import LoylyCore

/// Four pages, swipe or Digital Crown to flip, page dots at the bottom —
/// the same four screens as the Garmin original:
/// Live, HR chart, Saunas, Breaks.
struct ContentView: View {
    @EnvironmentObject private var controller: WorkoutController
    @AppStorage("hasSeenHeatWarning") private var hasSeenHeatWarning = false
    @State private var selection = 0

    var body: some View {
        if !hasSeenHeatWarning {
            HeatWarningView {
                hasSeenHeatWarning = true
            }
        } else {
            TabView(selection: $selection) {
                LiveView()
                    .tag(0)
                ChartView()
                    .tag(1)
                SaunasView()
                    .tag(2)
                BreaksView()
                    .tag(3)
            }
            .tabViewStyle(.page)
        }
    }
}
