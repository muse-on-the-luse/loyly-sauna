import SwiftUI

/// First-run heat warning. Shown once, before the first visit, and repeated
/// in the iPhone companion and the store listing. Wording follows Apple's
/// published guidance; a traditional sauna is outside the watch's rated
/// operating range and taking it in is at the user's own risk.
struct HeatWarningView: View {
    let onAcknowledge: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Label("Heat warning", systemImage: "thermometer.sun.fill")
                    .font(.headline)
                    .foregroundStyle(.orange)

                Text("Apple says Apple Watch Series and SE models are rated for 0–35 °C and should avoid saunas. Apple Watch Ultra can be worn on-wrist up to 55 °C, but should avoid saunas hotter than that. All models should avoid steam rooms.")
                Text("A traditional sauna at 80–100 °C is outside the watch's specification. If you take your watch in, you do so at your own risk — heat can damage the battery and seals, and may affect water resistance.")
                Text("Löyly tracks rounds, breaks and heart rate. It cannot measure temperature or breathing on Apple Watch, and it is not a medical device. Listen to your body, hydrate, and leave if you feel unwell.")
                Text("Tip: turn on Water Lock before entering so wet fingers and steam don't tap the screen.")

                Button("I understand") {
                    onAcknowledge()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .frame(maxWidth: .infinity)
            }
            .font(.caption)
            .padding(.horizontal, 4)
        }
    }
}
