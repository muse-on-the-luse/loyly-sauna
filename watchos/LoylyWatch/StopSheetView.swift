import SwiftUI
import LoylyCore

/// Save / Resume / Discard, shown after tapping Stop. The visit clock is
/// paused while this sheet is up, as on Garmin. Discard asks once more.
struct StopSheetView: View {
    @EnvironmentObject private var controller: WorkoutController
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDiscard = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text("Sauna visit")
                    .font(.headline)
                Text(summaryLine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if controller.healthAccessDenied {
                    Text("Health access is off, so this visit was timed only and cannot be saved to Health.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
                if let status = controller.statusMessage, controller.model.isFinished {
                    Text(status)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Button {
                    controller.saveVisit { endedCleanly in
                        if endedCleanly {
                            dismiss()
                        }
                    }
                } label: {
                    Text(saveButtonTitle)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(controller.isSaving || controller.model.isFinished)

                if controller.canResume {
                    Button {
                        controller.resumeFromStopSheet()
                        dismiss()
                    } label: {
                        Text("Resume")
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                    .disabled(controller.isSaving)
                }

                Button(role: .destructive) {
                    confirmingDiscard = true
                } label: {
                    Text(controller.model.isFinished ? "End without saving" : "Discard")
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.bordered)
                .disabled(controller.isSaving)
            }
            .padding(.horizontal, 4)
        }
        .confirmationDialog("Discard this visit?",
                            isPresented: $confirmingDiscard,
                            titleVisibility: .visible) {
            Button("Discard visit", role: .destructive) {
                controller.discardVisit()
                dismiss()
            }
            Button("Keep visit", role: .cancel) {}
        } message: {
            Text("The workout and its heart-rate data will not be saved.")
        }
    }

    private var saveButtonTitle: String {
        if controller.isSaving { return "Saving…" }
        return controller.healthAccessDenied ? "End visit" : "Save"
    }

    private var summaryLine: String {
        let model = controller.model
        return "\(model.entries) sauna entries · total \(loylyFormatTime(model.totalSeconds)) · sauna \(loylyFormatTime(model.saunaTotalSeconds))"
    }
}
