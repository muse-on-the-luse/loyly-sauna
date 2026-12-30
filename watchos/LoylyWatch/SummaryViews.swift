import SwiftUI
import LoylyCore

/// Screen 3 — Saunas: entries, total, average, longest, HR avg/max,
/// breathing avg, temp max. Breathing and temperature have no live API on
/// watchOS, so those rows show `--` / `--.-` rather than invented values.
struct SaunasView: View {
    @EnvironmentObject private var controller: WorkoutController

    var body: some View {
        let model = controller.model
        SummaryList(title: "SAUNAS", icon: "flame.fill", color: .orange, rows: [
            ("entries", "\(model.entries)"),
            ("total", loylyFormatTime(model.saunaTotalSeconds)),
            ("average", loylyFormatTime(model.saunaAverageSeconds)),
            ("longest", loylyFormatTime(model.saunaLongestSeconds)),
            ("HR avg/max", "\(number(model.saunaHeartRateAverage)) / \(number(model.saunaHeartRateMaximum))"),
            ("breathing", "--"),
            ("temp max", "--.-")
        ])
    }
}

/// Screen 4 — Breaks: breaks, total, average, longest, HR lowest, peak HR
/// after leaving the sauna, HR drop over 5 minutes (or to break end), and
/// the average drop across breaks.
struct BreaksView: View {
    @EnvironmentObject private var controller: WorkoutController

    var body: some View {
        let model = controller.model
        SummaryList(title: "BREAKS", icon: "snowflake", color: .blue, rows: [
            ("breaks", "\(model.breaks)"),
            ("total", loylyFormatTime(model.breakTotalSeconds)),
            ("average", loylyFormatTime(model.breakAverageSeconds)),
            ("longest", loylyFormatTime(model.breakLongestSeconds)),
            ("HR lowest", number(model.breakHeartRateMinimum)),
            ("peak after", number(model.peakHeartRateAfterSauna)),
            ("HR drop 5 min", drop(model.lastHeartRateDrop)),
            ("drop avg", drop(model.averageHeartRateDrop))
        ])
    }
}

private func number(_ value: Int?) -> String {
    value.map(String.init) ?? "--"
}

/// Drops are shown as a fall (`-32`); a rise would show as `+5` rather
/// than the Garmin screen's `--5`.
private func drop(_ value: Int?) -> String {
    guard let value else { return "--" }
    return value >= 0 ? "-\(value)" : "+\(-value)"
}

private struct SummaryList: View {
    let title: String
    let icon: String
    let color: Color
    let rows: [(String, String)]

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Label(title, systemImage: icon)
                    .font(.headline)
                    .foregroundStyle(color)
                    .padding(.bottom, 2)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack {
                        Text(row.0)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(row.1)
                            .monospacedDigit()
                    }
                    .font(.caption)
                }
            }
            .padding(.horizontal, 6)
        }
    }
}
