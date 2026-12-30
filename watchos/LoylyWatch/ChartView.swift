import SwiftUI
import LoylyCore

/// Screen 2 — heart-rate chart over the whole visit, orange shading for
/// sauna rounds, blue for breaks. Samples every 5 seconds, capped at 2880
/// (4 h) by the model. There is no temperature line: watchOS exposes no
/// live temperature sensor to apps, so the legend shows `--.-` instead of
/// inventing a series.
struct ChartView: View {
    @EnvironmentObject private var controller: WorkoutController

    private var model: SaunaSessionModel { controller.model }

    var body: some View {
        VStack(spacing: 4) {
            Label("HR chart", systemImage: "heart.fill")
                .font(.headline)
                .foregroundStyle(.red)

            if model.samples.count < 2 {
                Spacer()
                Text(model.isStarted ? "Collecting…" : "Start a visit to see your chart")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            } else {
                Canvas { context, size in
                    drawChart(context: &context, size: size)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            legend
        }
        .padding(.horizontal, 4)
    }

    private var legend: some View {
        VStack(spacing: 1) {
            Text("HR \(model.currentHeartRate.map(String.init) ?? "--")  (\(Int(heartRateLow))–\(Int(heartRateHigh)))")
                .foregroundStyle(.red)
            Text("temp --.- °C (no live sensor)")
                .foregroundStyle(.orange)
        }
        .font(.caption2)
        .monospacedDigit()
    }

    /// Same scale as the Garmin chart: 40–140 bpm, stretching if needed.
    private var heartRateLow: Double { 40 }
    private var heartRateHigh: Double {
        let peak = model.samples.compactMap(\.heartRate).max() ?? 0
        return max(140, Double(peak) + 10)
    }

    private func drawChart(context: inout GraphicsContext, size: CGSize) {
        let samples = model.samples
        guard samples.count >= 2, size.width > 0, size.height > 0 else { return }
        let low = heartRateLow
        let high = heartRateHigh
        let count = Double(samples.count)

        func x(forIndex index: Int) -> CGFloat {
            size.width * CGFloat(Double(index) / count)
        }
        func y(forHeartRate heartRate: Int) -> CGFloat {
            let fraction = (Double(heartRate) - low) / (high - low)
            let clamped = min(1, max(0, fraction))
            return size.height * CGFloat(1 - clamped)
        }

        // Phase shading: one run of same-phase samples at a time.
        var runStart = 0
        for index in 1...samples.count {
            let phaseChanged = index == samples.count
                || samples[index].phase != samples[runStart].phase
            guard phaseChanged else { continue }
            let rect = CGRect(x: x(forIndex: runStart),
                              y: 0,
                              width: x(forIndex: index) - x(forIndex: runStart),
                              height: size.height)
            let color = samples[runStart].phase == .sauna
                ? Color.orange.opacity(0.28)
                : Color.blue.opacity(0.28)
            context.fill(Path(rect), with: .color(color))
            runStart = index
        }

        // Heart-rate line; gaps where there was no reading break the line
        // rather than interpolating across a dropout.
        var path = Path()
        var penDown = false
        for (index, sample) in samples.enumerated() {
            guard let heartRate = sample.heartRate else {
                penDown = false
                continue
            }
            let point = CGPoint(x: x(forIndex: index), y: y(forHeartRate: heartRate))
            if penDown {
                path.addLine(to: point)
            } else {
                path.move(to: point)
                penDown = true
            }
        }
        context.stroke(path, with: .color(.red), lineWidth: 2)
    }
}
