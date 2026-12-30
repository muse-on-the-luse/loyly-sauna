import SwiftUI

struct CompanionView: View {
    // Placeholder: point this at the public source repository before
    // submitting. The Garmin original lives at this address today.
    private let sourceURL = URL(string: "https://github.com/muse-on-the-luse/loyly-sauna")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    howItWorks
                    sensorTruth
                    heatDisclaimer
                    openSource
                }
                .padding()
            }
            .navigationTitle("Löyly")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Löyly — Sauna Tracker", systemImage: "flame.fill")
                .font(.title2.bold())
                .foregroundStyle(.orange)
            Text("Born in Höngg, Zürich. Löyly is Finnish for the steam that rises off the stones. Track every sauna round and every break on your Apple Watch, with heart rate and post-sauna recovery.")
            Text("Open the Löyly app on your watch to start a visit. It opens with a break — tap the big button at the cabin door going in and coming out. Swipe or turn the Digital Crown for the heart-rate chart, sauna totals and break totals.")
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How a visit works").font(.headline)
            step(1, "Start visit", "The clock opens with a break: changing, shower, bench.")
            step(2, "Enter / Leave sauna", "One big button at the cabin door. The watch taps your wrist to confirm.")
            step(3, "Cool down", "Löyly watches your heart-rate peak after leaving and how far it drops in 5 minutes.")
            step(4, "Stop, then Save", "The visit is saved to Apple Health as a workout, with a lap for each sauna and break segment.")
            Text("Tip: turn on Water Lock before entering so wet fingers and steam don't tap the screen. Press and hold the Digital Crown to unlock afterwards.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var sensorTruth: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What it measures — honestly").font(.headline)
            Text("Heart rate, live, during the visit. Apple Watch does not expose a live temperature or breathing-rate sensor to apps, so those cards show --.- and -- rather than invented numbers. If Apple opens those sensors up, Löyly will light them up.")
            Text("No accounts, no network, no analytics, no tracking. The only data saved is the workout you choose to save to your own Apple Health.")
        }
    }

    private var heatDisclaimer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Heat warning", systemImage: "thermometer.sun.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("Apple says Apple Watch Series and SE models are rated for 0–35 °C and should avoid saunas. Apple Watch Ultra can be worn on-wrist up to 55 °C, but should avoid saunas hotter than that. All models should avoid steam rooms.")
            Text("A traditional sauna at 80–100 °C is outside the watch's specification. If you take your watch in, you do so at your own risk — heat can damage the battery and seals, and may affect water resistance. Löyly is not a medical device; listen to your body, hydrate, and leave if you feel unwell.")
        }
    }

    private var openSource: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Free and open source").font(.headline)
            Text("Löyly is free, MIT-licensed, and developed in the open — the same tracker that started on Garmin watches.")
            Link(destination: sourceURL) {
                Label("Source code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
            }
        }
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .frame(width: 28, height: 28)
                .background(Color.orange.opacity(0.2), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    CompanionView()
}
