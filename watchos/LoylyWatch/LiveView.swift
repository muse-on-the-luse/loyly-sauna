import SwiftUI
import LoylyCore

/// Screen 1 — Live: SAUNA/BREAK band with entry number, big segment time,
/// total + sauna time, HR / BRPM / TEMP cards, one huge toggle button.
/// Breathing and temperature have no live API on watchOS and always show
/// `--` / `--.-`; heart rate shows `--` until a reading arrives.
struct LiveView: View {
    @EnvironmentObject private var controller: WorkoutController
    @State private var showingStopSheet = false

    private var model: SaunaSessionModel { controller.model }

    var body: some View {
        VStack(spacing: 4) {
            phaseBand
            segmentTime
            totalsLine
            sensorCards
            toggleButton
            if let status = controller.statusMessage, !model.isStarted {
                Text(status)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 2)
        .sheet(isPresented: $showingStopSheet) {
            StopSheetView()
                .environmentObject(controller)
        }
    }

    private var phaseBand: some View {
        HStack {
            Image(systemName: bandIcon)
            Text(bandLabel)
                .font(.headline)
            Image(systemName: bandIcon)
            Spacer()
            if model.isStarted, model.isRunning {
                Button {
                    controller.pauseForStopSheet()
                    showingStopSheet = true
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop visit")
            }
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(bandColor, in: RoundedRectangle(cornerRadius: 10))
    }

    private var bandLabel: String {
        guard model.isStarted else { return "LÖYLY" }
        return "\(model.phase.displayName) \(model.currentSegmentIndex)"
    }

    private var bandIcon: String {
        if !model.isStarted || model.isInSauna { return "flame.fill" }
        return "snowflake"
    }

    private var bandColor: Color {
        if !model.isStarted { return .orange }
        return model.isInSauna ? .orange : .blue
    }

    private var segmentTime: some View {
        Text(model.isStarted ? loylyFormatTime(model.segmentSeconds) : "0:00")
            .font(.system(size: 40, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.6)
            .lineLimit(1)
    }

    private var totalsLine: some View {
        Group {
            if model.isStarted {
                Text("total \(loylyFormatTime(model.totalSeconds))  sauna \(loylyFormatTime(model.saunaTotalSeconds))")
            } else {
                Text("opens with a break")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }

    private var sensorCards: some View {
        HStack(spacing: 4) {
            SensorCard(icon: "heart.fill",
                       value: model.currentHeartRate.map(String.init) ?? "--",
                       label: "HR",
                       color: .red)
            // No live breathing API on watchOS — always `--`.
            SensorCard(icon: "wind",
                       value: "--",
                       label: "BRPM",
                       color: .green)
            // No live temperature API on watchOS — always `--.-`.
            SensorCard(icon: "thermometer.medium",
                       value: "--.-",
                       label: "TEMP",
                       color: .orange)
        }
    }

    @ViewBuilder
    private var toggleButton: some View {
        if !model.isStarted {
            Button {
                controller.startVisit()
            } label: {
                Text(controller.isStarting ? "Starting…" : "Start visit")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .disabled(controller.isStarting)
        } else {
            Button {
                controller.togglePhase()
            } label: {
                Label(model.isInSauna ? "Leave sauna" : "Enter sauna",
                      systemImage: model.isInSauna ? "snowflake" : "flame.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(model.isInSauna ? .blue : .orange)
            .disabled(!model.isRunning)
        }
    }
}

private struct SensorCard: View {
    let icon: String
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 1) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundStyle(color)
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10))
    }
}
