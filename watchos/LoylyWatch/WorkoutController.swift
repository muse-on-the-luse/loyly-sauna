import Foundation
import HealthKit
import WatchKit
import LoylyCore

/// Owns the session model, the 1-second timer and the HealthKit workout
/// session. All published state is mutated on the main queue; HealthKit
/// delegate callbacks arrive on arbitrary queues and hop to main first.
///
/// Sensor truth on watchOS: live heart rate only. There is no public live
/// temperature or breathing API, so those cards show `--.-` / `--` and no
/// such values are ever written to the saved workout.
///
/// If HealthKit authorization is denied (or the session fails to start),
/// the visit still times normally with heart rate shown as `--`; saving
/// then simply ends the visit without writing a workout, and the UI says so.
final class WorkoutController: NSObject, ObservableObject, @unchecked Sendable {

    @Published private(set) var model = SaunaSessionModel()
    /// True when a HealthKit workout is actually being recorded.
    @Published private(set) var isRecordingToHealth = false
    /// True after authorization was refused or HealthKit is unavailable:
    /// timer-only mode.
    @Published private(set) var healthAccessDenied = false
    @Published private(set) var isStarting = false
    @Published private(set) var isSaving = false
    /// Short user-facing status ("Saved to Health", error text, ...).
    @Published var statusMessage: String?

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var timer: Timer?

    private var visitStartDate: Date?
    private var segmentStartDate: Date?
    /// Wall-clock time the current segment spent paused (stop sheet or
    /// system pause), subtracted from segment-event end dates so event
    /// intervals match the model's paused-excluded durations.
    private var segmentPausedDuration: TimeInterval = 0
    private var pausedAt: Date?
    private var lastHeartRate: Int?
    private var lastHeartRateDate: Date?
    /// Set while paused from the Save/Resume/Discard sheet, so a system
    /// resume event does not restart the clock behind the sheet.
    private var pausedForStopSheet = false

    /// A heart-rate reading older than this is treated as no reading, so
    /// stale values never enter the aggregates or the chart.
    private static let heartRateFreshnessSeconds: TimeInterval = 10

    private var heartRateType: HKQuantityType {
        HKQuantityType(.heartRate)
    }

    // MARK: - Start

    func startVisit() {
        guard !model.isStarted, !isStarting else { return }
        statusMessage = nil
        guard HKHealthStore.isHealthDataAvailable() else {
            healthAccessDenied = true
            beginVisit(recordToHealth: false)
            return
        }
        isStarting = true
        let shareTypes: Set<HKSampleType> = [HKObjectType.workoutType(), heartRateType]
        let readTypes: Set<HKObjectType> = [heartRateType]
        healthStore.requestAuthorization(toShare: shareTypes, read: readTypes) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isStarting = false
                // `success` only means the request completed; whether the
                // user granted write access is checked via authorization
                // status. Read denial is not directly observable (by
                // design) — in that case heart rate simply never arrives
                // and shows `--`, while the timer keeps working.
                let workoutStatus = self.healthStore.authorizationStatus(for: HKObjectType.workoutType())
                let heartRateStatus = self.healthStore.authorizationStatus(for: self.heartRateType)
                let granted = workoutStatus == .sharingAuthorized
                    && heartRateStatus == .sharingAuthorized
                self.healthAccessDenied = !granted
                self.beginVisit(recordToHealth: granted)
            }
        }
    }

    private func beginVisit(recordToHealth: Bool) {
        model.start()
        let now = Date()
        visitStartDate = now
        segmentStartDate = now
        segmentPausedDuration = 0
        pausedAt = nil
        lastHeartRate = nil
        lastHeartRateDate = nil
        pausedForStopSheet = false
        startTimer()
        playHaptic(.start)
        if recordToHealth {
            startHealthKitSession(startDate: now)
        } else {
            isRecordingToHealth = false
        }
    }

    private func startHealthKitSession(startDate: Date) {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .other
        configuration.locationType = .indoor
        do {
            let session = try HKWorkoutSession(healthStore: healthStore,
                                               configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(
                healthStore: healthStore,
                workoutConfiguration: configuration)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            session.startActivity(with: startDate)
            builder.beginCollection(withStart: startDate) { [weak self] success, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if success {
                        self.isRecordingToHealth = true
                    } else {
                        // Recording never started: tear the session down so
                        // Save behaves as the timer-only path the UI shows.
                        self.builder?.discardWorkout()
                        self.session?.end()
                        self.builder = nil
                        self.session = nil
                        self.isRecordingToHealth = false
                        self.healthAccessDenied = true
                        self.statusMessage = "Health recording unavailable — timer only. "
                            + (error?.localizedDescription ?? "")
                    }
                }
            }
        } catch {
            session = nil
            builder = nil
            isRecordingToHealth = false
            healthAccessDenied = true
            statusMessage = "Health recording unavailable — timer only."
        }
    }

    // MARK: - Toggle (cabin door)

    func togglePhase() {
        guard model.isStarted, model.isRunning else { return }
        let closingSegmentStart = segmentStartDate
        model.togglePhase()
        // After toggling, the just-closed segment (with its duration) is
        // second-to-last; the last is the newly opened one.
        let closingSegment = model.segments.count >= 2
            ? model.segments[model.segments.count - 2]
            : nil
        let now = Date()
        let closingSegmentEnd = now.addingTimeInterval(-segmentPausedDuration)
        segmentStartDate = now
        segmentPausedDuration = 0
        // Stronger entering the sauna than leaving, as on Garmin.
        playHaptic(model.isInSauna ? .notification : .directionDown)
        if let closingSegment, let closingSegmentStart {
            addSegmentEvent(segment: closingSegment,
                            start: closingSegmentStart,
                            end: closingSegmentEnd)
        }
    }

    /// One lap event per sauna/break segment, with phase metadata, mirroring
    /// the Garmin laps. Events are added as each segment closes (and for the
    /// final segment at save time).
    private func addSegmentEvent(segment: SaunaSessionModel.Segment,
                                 start: Date,
                                 end: Date,
                                 completion: (() -> Void)? = nil) {
        guard let builder, end > start else {
            completion?()
            return
        }
        var metadata: [String: Any] = [
            "LoylyPhase": segment.phase.metadataValue,
            "LoylyIndex": NSNumber(value: segment.index)
        ]
        if let duration = segment.durationSeconds {
            metadata["LoylyDurationSeconds"] = NSNumber(value: duration)
        }
        let event = HKWorkoutEvent(
            type: .lap,
            dateInterval: DateInterval(start: start, end: end),
            metadata: metadata)
        builder.addWorkoutEvents([event]) { _, _ in
            // A failed event must not lose the workout; segment times are
            // also in the summary metadata.
            completion?()
        }
    }

    // MARK: - Stop sheet: pause / resume

    func pauseForStopSheet() {
        guard model.isStarted, model.isRunning else { return }
        pausedForStopSheet = true
        pausedAt = Date()
        model.pause()
        session?.pause()
        stopTimer()
    }

    func resumeFromStopSheet() {
        guard model.isStarted, !model.isFinished else { return }
        pausedForStopSheet = false
        accumulatePausedDuration()
        model.resume()
        session?.resume()
        startTimer()
    }

    var canResume: Bool {
        model.isStarted && !model.isFinished
    }

    // MARK: - Save / discard

    /// Save the workout to Health (when recording) and reset for the next
    /// visit. Completion reports whether the visit ended cleanly; on a
    /// HealthKit failure the finished model is kept so the user can still
    /// discard/end from the stop sheet, but it can no longer be resumed
    /// (the session has ended).
    func saveVisit(completion: @escaping (Bool) -> Void) {
        guard model.isStarted, !isSaving else {
            completion(false)
            return
        }
        let finalSegment = model.segments.last
        let finalSegmentStart = segmentStartDate
        accumulatePausedDuration()
        model.prepareForSave()
        stopTimer()
        pausedForStopSheet = false

        guard let builder, let session else {
            // Timer-only visit: nothing was recorded, say so plainly.
            statusMessage = healthAccessDenied
                ? "Visit ended. Nothing saved to Health (access off)."
                : "Visit ended."
            resetAfterVisit()
            completion(true)
            return
        }

        isSaving = true
        let endDate = Date()
        let metadata = model.workoutMetadata()
        let finish: () -> Void = { [weak self] in
            guard let self else { return }
            builder.addMetadata(metadata) { _, _ in
                session.end()
                builder.endCollection(withEnd: endDate) { [weak self] success, error in
                    guard success else {
                        DispatchQueue.main.async {
                            guard let self else { return }
                            self.isSaving = false
                            self.statusMessage = "Could not save workout: "
                                + (error?.localizedDescription ?? "unknown error")
                            completion(false)
                        }
                        return
                    }
                    builder.finishWorkout { [weak self] workout, error in
                        DispatchQueue.main.async {
                            guard let self else { return }
                            self.isSaving = false
                            if workout != nil {
                                self.statusMessage = "Saved to Health."
                                self.resetAfterVisit()
                                completion(true)
                            } else {
                                self.statusMessage = "Could not save workout: "
                                    + (error?.localizedDescription ?? "unknown error")
                                completion(false)
                            }
                        }
                    }
                }
            }
        }
        if let finalSegment, let finalSegmentStart {
            // The final segment's model duration is only known after
            // prepareForSave(); rebuild it from the closed model segment.
            let closed = model.segments.last ?? finalSegment
            addSegmentEvent(segment: closed,
                            start: finalSegmentStart,
                            end: endDate.addingTimeInterval(-segmentPausedDuration),
                            completion: finish)
        } else {
            finish()
        }
    }

    func discardVisit() {
        stopTimer()
        pausedForStopSheet = false
        builder?.discardWorkout()
        session?.end()
        statusMessage = "Visit discarded."
        resetAfterVisit()
    }

    private func resetAfterVisit() {
        session = nil
        builder = nil
        isRecordingToHealth = false
        visitStartDate = nil
        segmentStartDate = nil
        segmentPausedDuration = 0
        pausedAt = nil
        lastHeartRate = nil
        lastHeartRateDate = nil
        model.reset()
    }

    // MARK: - Timer

    private func startTimer() {
        stopTimer()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.model.tick(heartRate: self.freshHeartRate())
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func freshHeartRate() -> Int? {
        guard let lastHeartRate, let lastHeartRateDate,
              Date().timeIntervalSince(lastHeartRateDate) <= Self.heartRateFreshnessSeconds
        else { return nil }
        return lastHeartRate
    }

    private func accumulatePausedDuration() {
        if let pausedAt {
            segmentPausedDuration += Date().timeIntervalSince(pausedAt)
            self.pausedAt = nil
        }
    }

    private func playHaptic(_ type: WKHapticType) {
        WKInterfaceDevice.current().play(type)
    }
}

// MARK: - HKWorkoutSessionDelegate

extension WorkoutController: HKWorkoutSessionDelegate {
    func workoutSession(_ workoutSession: HKWorkoutSession,
                        didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState,
                        date: Date) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.model.isStarted, !self.model.isFinished else { return }
            switch toState {
            case .paused:
                // System-initiated pause (e.g. from another app): freeze
                // the model clock to match the workout.
                if self.model.isRunning {
                    self.pausedAt = Date()
                    self.model.pause()
                    self.stopTimer()
                }
            case .running:
                if !self.model.isRunning, !self.pausedForStopSheet {
                    self.accumulatePausedDuration()
                    self.model.resume()
                    self.startTimer()
                }
            default:
                break
            }
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession,
                        didFailWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isRecordingToHealth = false
            self.statusMessage = "Health recording stopped: \(error.localizedDescription)"
        }
    }
}

// MARK: - HKLiveWorkoutBuilderDelegate

extension WorkoutController: HKLiveWorkoutBuilderDelegate {
    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                        didCollectDataOf collectedTypes: Set<HKSampleType>) {
        guard collectedTypes.contains(heartRateType),
              let statistics = workoutBuilder.statistics(for: heartRateType),
              let quantity = statistics.mostRecentQuantity() else { return }
        let bpm = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        guard bpm > 0 else { return }
        let rounded = Int(bpm.rounded())
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lastHeartRate = rounded
            self.lastHeartRateDate = Date()
            // Refresh the displayed value immediately; aggregates still
            // accumulate on the 1-second tick, as on Garmin.
            self.model.updateHeartRate(rounded)
        }
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // Pause/resume events are generated by the session itself; segment
        // lap events are added explicitly in togglePhase()/saveVisit().
    }
}
