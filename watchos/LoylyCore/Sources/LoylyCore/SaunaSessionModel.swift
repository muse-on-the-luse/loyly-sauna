import Foundation

/// Pure sauna-visit session logic, ported from the Garmin original
/// (`sauna-fenix/source/SaunaApp.mc`, class `SaunaModel`).
///
/// Foundation only — no HealthKit, no SwiftUI — so the behaviour can be unit
/// tested on a Mac with `swift test`. The watch app drives this model with a
/// 1-second timer and the latest heart-rate reading (or `nil` when there is
/// no reading: authorization denied, sensor dropout, no watch contact).
///
/// Behaviour notes, matching the Garmin app:
/// - A visit opens with a BREAK (changing, shower, bench), not sauna.
/// - One toggle at the cabin door: BREAK -> SAUNA n, SAUNA -> BREAK n.
/// - Heart-rate aggregates only accumulate on ticks that carry a reading.
///   In particular the 5-minute post-sauna drop window only advances on
///   ticks with a heart-rate reading; a dropout stretches the window in
///   wall-clock time rather than fabricating a measurement.
/// - Averages include the in-progress segment (its seconds and its count),
///   exactly as on Garmin. Longest also includes the in-progress segment
///   while it is running; the final saved value is the same either way.
/// - There is deliberately no temperature or breathing state here: watchOS
///   exposes no live API for either, and this model never invents a value
///   the platform did not provide. The UI shows `--.-` / `--`.
public struct SaunaSessionModel: Equatable, Sendable {

    public enum Phase: String, Equatable, Sendable {
        case sauna
        /// A break segment (changing, shower, bench, cooling down).
        /// Named `breakPhase` because `break` is a Swift keyword.
        case breakPhase

        public var displayName: String {
            switch self {
            case .sauna: return "SAUNA"
            case .breakPhase: return "BREAK"
            }
        }

        /// Stable string used in workout-event metadata.
        public var metadataValue: String {
            switch self {
            case .sauna: return "sauna"
            case .breakPhase: return "break"
            }
        }
    }

    /// One sauna or break segment, in model seconds (paused time excluded).
    public struct Segment: Equatable, Sendable {
        public let phase: Phase
        /// Entry number for sauna segments, break number for breaks (1-based).
        public let index: Int
        public let startSecond: Int
        /// `nil` while the segment is still open.
        public internal(set) var endSecond: Int?

        public var durationSeconds: Int? {
            guard let endSecond else { return nil }
            return endSecond - startSecond
        }
    }

    /// One chart sample, taken every `sampleEverySeconds` ticks.
    public struct Sample: Equatable, Sendable {
        public let second: Int
        /// `nil` when no heart-rate reading was available at sample time.
        public let heartRate: Int?
        public let phase: Phase
    }

    public static let sampleEverySeconds = 5
    /// 4 hours of samples at 5-second spacing, as on Garmin.
    public static let maxSamples = 2880
    /// Post-sauna heart-rate drop is measured over this window.
    public static let heartRateDropWindowSeconds = 300

    // MARK: - Session state

    public private(set) var isStarted = false
    public private(set) var isRunning = false
    /// True after `prepareForSave()`; the visit can no longer be resumed.
    public private(set) var isFinished = false
    public private(set) var phase: Phase = .breakPhase
    /// Sauna entries so far, including one in progress.
    public private(set) var entries = 0
    /// Breaks so far, including the opening break and one in progress.
    public private(set) var breaks = 0

    public private(set) var totalSeconds = 0
    public private(set) var segmentSeconds = 0
    public private(set) var saunaTotalSeconds = 0
    public private(set) var breakTotalSeconds = 0

    /// Latest heart-rate reading for display, `nil` when unavailable.
    /// Never 0: a missing sensor is `nil`, shown as `--`.
    public private(set) var currentHeartRate: Int?

    public private(set) var segments: [Segment] = []
    public private(set) var samples: [Sample] = []

    // MARK: - Aggregates (private storage, public computed views)

    private var saunaLongestClosedSeconds = 0
    private var breakLongestClosedSeconds = 0

    private var saunaHeartRateSum = 0
    private var saunaHeartRateCount = 0
    private var saunaHeartRateMax = 0
    private var breakHeartRateMin: Int?

    // Post-sauna recovery. `secondsSinceExit == nil` means no measurement
    // is in flight (never left a sauna, or the drop was already taken).
    private var secondsSinceExit: Int?
    private var peakAfterExit = 0
    private var heartRateAtWindowEnd: Int?
    private var lastDrop: Int?
    private var dropSum = 0
    private var dropCount = 0

    private var tickCount = 0

    public init() {}

    // MARK: - Computed summaries

    public var isInSauna: Bool { phase == .sauna }

    /// Number shown in the phase band: SAUNA `entries`, BREAK `breaks`.
    public var currentSegmentIndex: Int {
        phase == .sauna ? entries : breaks
    }

    public var saunaLongestSeconds: Int {
        max(saunaLongestClosedSeconds, phase == .sauna ? segmentSeconds : 0)
    }

    public var breakLongestSeconds: Int {
        max(breakLongestClosedSeconds, phase == .breakPhase ? segmentSeconds : 0)
    }

    /// Integer division, as on Garmin; 0 when there are no entries yet.
    public var saunaAverageSeconds: Int {
        entries > 0 ? saunaTotalSeconds / entries : 0
    }

    public var breakAverageSeconds: Int {
        breaks > 0 ? breakTotalSeconds / breaks : 0
    }

    public var saunaHeartRateAverage: Int? {
        saunaHeartRateCount > 0 ? saunaHeartRateSum / saunaHeartRateCount : nil
    }

    public var saunaHeartRateMaximum: Int? {
        saunaHeartRateMax > 0 ? saunaHeartRateMax : nil
    }

    public var breakHeartRateMinimum: Int? { breakHeartRateMin }

    /// Highest heart rate seen since last leaving the sauna (starting from
    /// the exit reading). Persists after the drop is taken, for display.
    public var peakHeartRateAfterSauna: Int? {
        peakAfterExit > 0 ? peakAfterExit : nil
    }

    /// Peak-after minus heart rate 5 minutes after exit, or at break end /
    /// save if that came sooner. `nil` until the first measurement completes.
    public var lastHeartRateDrop: Int? { lastDrop }

    public var averageHeartRateDrop: Int? {
        dropCount > 0 ? dropSum / dropCount : nil
    }

    public var heartRateDropMeasurementCount: Int { dropCount }

    // MARK: - Lifecycle

    /// Begin a visit. Opens with a break, as on Garmin.
    public mutating func start() {
        self = SaunaSessionModel()
        isStarted = true
        isRunning = true
        phase = .breakPhase
        breaks = 1
        segments = [Segment(phase: .breakPhase, index: 1, startSecond: 0, endSecond: nil)]
    }

    /// The cabin-door toggle: BREAK -> SAUNA n, SAUNA -> BREAK n.
    /// Ignored unless the visit is running (Garmin ignores LAP while stopped).
    public mutating func togglePhase() {
        guard isStarted, isRunning, !isFinished else { return }
        closeCurrentSegment()
        if phase == .breakPhase {
            phase = .sauna
            entries += 1
            // A break that ended early still yields a drop measurement,
            // taken against the current reading.
            finishDropMeasurement()
        } else {
            phase = .breakPhase
            breaks += 1
            secondsSinceExit = 0
            peakAfterExit = currentHeartRate ?? 0
            heartRateAtWindowEnd = nil
        }
        segmentSeconds = 0
        segments.append(Segment(phase: phase,
                                index: currentSegmentIndex,
                                startSecond: totalSeconds,
                                endSecond: nil))
    }

    /// Stop the clock (Save / Resume / Discard menu). Ticks while paused
    /// only refresh the displayed heart rate; nothing accumulates.
    public mutating func pause() {
        if isRunning { isRunning = false }
    }

    public mutating func resume() {
        if isStarted, !isFinished { isRunning = true }
    }

    /// Finalise for saving: take any pending drop measurement against the
    /// current reading and close the open segment. Idempotent — calling it
    /// twice never double-counts a drop. After this the visit is finished
    /// and cannot be resumed or toggled.
    public mutating func prepareForSave() {
        guard isStarted, !isFinished else { return }
        finishDropMeasurement()
        closeCurrentSegment()
        isRunning = false
        isFinished = true
    }

    /// Back to the pre-visit state (after save or discard).
    public mutating func reset() {
        self = SaunaSessionModel()
    }

    // MARK: - Ticking

    /// Update the displayed heart rate without accumulating anything.
    /// Non-positive readings are treated as "no reading".
    public mutating func updateHeartRate(_ heartRate: Int?) {
        currentHeartRate = Self.validHeartRate(heartRate)
    }

    /// One second of visit time. Pass the latest heart-rate reading, or
    /// `nil` when there is none. Before start / while paused this only
    /// refreshes the displayed heart rate, as on Garmin.
    public mutating func tick(heartRate: Int?) {
        updateHeartRate(heartRate)
        guard isStarted, isRunning, !isFinished else { return }

        tickCount += 1
        totalSeconds += 1
        segmentSeconds += 1
        if phase == .sauna {
            saunaTotalSeconds += 1
        } else {
            breakTotalSeconds += 1
        }

        if let heartRate = currentHeartRate {
            if phase == .sauna {
                saunaHeartRateSum += heartRate
                saunaHeartRateCount += 1
                if heartRate > saunaHeartRateMax { saunaHeartRateMax = heartRate }
            } else {
                if breakHeartRateMin == nil || heartRate < (breakHeartRateMin ?? Int.max) {
                    breakHeartRateMin = heartRate
                }
            }

            if var sinceExit = secondsSinceExit {
                sinceExit += 1
                secondsSinceExit = sinceExit
                if heartRate > peakAfterExit { peakAfterExit = heartRate }
                if sinceExit >= Self.heartRateDropWindowSeconds,
                   heartRateAtWindowEnd == nil {
                    heartRateAtWindowEnd = heartRate
                    finishDropMeasurement()
                }
            }
        }

        if tickCount % Self.sampleEverySeconds == 0,
           samples.count < Self.maxSamples {
            samples.append(Sample(second: totalSeconds,
                                  heartRate: currentHeartRate,
                                  phase: phase))
        }
    }

    /// Advance several seconds at once (e.g. after the timer coalesced).
    /// Each second is ticked individually so aggregates, the drop window
    /// and sampling behave exactly as with 1-second ticks. Callers should
    /// pass `nil` heart rate for seconds where the reading is stale rather
    /// than repeating an old value into the aggregates.
    public mutating func advance(seconds: Int, heartRate: Int?) {
        guard seconds > 0 else { return }
        for _ in 0..<seconds {
            tick(heartRate: heartRate)
        }
    }

    // MARK: - Workout metadata

    /// Metadata keys written to the saved `HKWorkout`. Temperature and
    /// breathing keys are omitted entirely on watchOS — there is no live
    /// sensor value to store, and none is invented.
    public enum MetadataKey {
        public static let saunaEntries = "LoylySaunaEntries"
        public static let breaks = "LoylyBreaks"
        public static let saunaSeconds = "LoylySaunaSeconds"
        public static let breakSeconds = "LoylyBreakSeconds"
        public static let saunaHeartRateAverage = "LoylySaunaHeartRateAverage"
        public static let saunaHeartRateMaximum = "LoylySaunaHeartRateMaximum"
        public static let peakHeartRateAfterSauna = "LoylyPeakHeartRateAfterSauna"
        public static let heartRateDrop5Min = "LoylyHeartRateDrop5Min"
        public static let heartRateDropAverage = "LoylyHeartRateDropAverage"
    }

    /// Summary metadata for the saved workout. Call after
    /// `prepareForSave()`. Optional values are omitted when the underlying
    /// measurement never happened (e.g. no heart-rate data at all).
    public func workoutMetadata() -> [String: Any] {
        var metadata: [String: Any] = [
            MetadataKey.saunaEntries: NSNumber(value: entries),
            MetadataKey.breaks: NSNumber(value: breaks),
            MetadataKey.saunaSeconds: NSNumber(value: saunaTotalSeconds),
            MetadataKey.breakSeconds: NSNumber(value: breakTotalSeconds)
        ]
        if let saunaHeartRateAverage {
            metadata[MetadataKey.saunaHeartRateAverage] = NSNumber(value: saunaHeartRateAverage)
        }
        if let saunaHeartRateMaximum {
            metadata[MetadataKey.saunaHeartRateMaximum] = NSNumber(value: saunaHeartRateMaximum)
        }
        if let peakHeartRateAfterSauna {
            metadata[MetadataKey.peakHeartRateAfterSauna] = NSNumber(value: peakHeartRateAfterSauna)
        }
        if let lastHeartRateDrop {
            metadata[MetadataKey.heartRateDrop5Min] = NSNumber(value: lastHeartRateDrop)
        }
        if let averageHeartRateDrop {
            metadata[MetadataKey.heartRateDropAverage] = NSNumber(value: averageHeartRateDrop)
        }
        return metadata
    }

    // MARK: - Private helpers

    private static func validHeartRate(_ heartRate: Int?) -> Int? {
        guard let heartRate, heartRate > 0 else { return nil }
        return heartRate
    }

    private mutating func closeCurrentSegment() {
        if phase == .sauna {
            saunaLongestClosedSeconds = max(saunaLongestClosedSeconds, segmentSeconds)
        } else {
            breakLongestClosedSeconds = max(breakLongestClosedSeconds, segmentSeconds)
        }
        if !segments.isEmpty, segments[segments.count - 1].endSecond == nil {
            segments[segments.count - 1].endSecond = totalSeconds
        }
    }

    /// Take the pending drop measurement, if any. Needs a peak and a
    /// current reading; without either, the measurement is abandoned
    /// (Garmin behaviour) rather than estimated.
    private mutating func finishDropMeasurement() {
        if secondsSinceExit != nil, peakAfterExit > 0, let heartRate = currentHeartRate {
            let endHeartRate = heartRateAtWindowEnd ?? heartRate
            let drop = peakAfterExit - endHeartRate
            lastDrop = drop
            dropSum += drop
            dropCount += 1
        }
        secondsSinceExit = nil
    }
}

/// Format model seconds the way the Garmin screens do: `m:ss`, or
/// `h:mm:ss` past an hour.
public func loylyFormatTime(_ seconds: Int) -> String {
    let clamped = max(0, seconds)
    let hours = clamped / 3600
    let minutes = (clamped % 3600) / 60
    let secs = clamped % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
}
