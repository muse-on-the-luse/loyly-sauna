package ch.loyly.sauna.model

/**
 * Pure-Kotlin port of the Garmin Löyly session model
 * (sauna-fenix/source/SaunaApp.mc, class SaunaModel). No Android imports,
 * so it is unit-testable on the JVM.
 *
 * Behaviour ported exactly:
 *  - a visit opens with a BREAK (changing, shower, bench), not sauna;
 *  - one toggle at the cabin door: BREAK -> SAUNA n, SAUNA -> BREAK n;
 *  - post-sauna recovery: on exit, peakAfter starts at the exit HR and
 *    tracks the max during the break; at 300 s after exit (or break end /
 *    save) drop = peakAfter - HR then; averages accumulate across breaks;
 *  - chart samples every 5 s, capped at 2880 (4 h);
 *  - temperature alarm at >= 44.0 C, re-armed below 42.5 C;
 *  - missing sensors stay null (rendered "--" / "--.-"), never 0.
 */
enum class Phase { BREAK, SAUNA }

/** One closed sauna/break segment, wall-clock, for Health Connect. */
data class SegmentRecord(
    val phase: Phase,
    val startEpochMs: Long,
    val endEpochMs: Long,
) {
    val durationS: Long get() = (endEpochMs - startEpochMs) / 1000
}

/** One heart-rate reading, wall-clock, for Health Connect. */
data class HrSample(val epochMs: Long, val bpm: Int)

/** One 5-second chart point. Null = sensor not available at that moment. */
data class ChartSample(val hr: Int?, val tempC: Float?, val phase: Phase)

/** Summary handed to the saver when a visit is finished. */
data class SessionSummary(
    val startEpochMs: Long,
    val endEpochMs: Long,
    val entries: Int,
    val breaks: Int,
    val totalS: Int,
    val saunaTotalS: Int,
    val breakTotalS: Int,
    val saunaLongestS: Int,
    val breakLongestS: Int,
    val saunaHrAvg: Int?,
    val saunaHrMax: Int?,
    val saunaBrpmAvg: Float?,
    val tempMaxC: Float?,
    val breakHrMin: Int?,
    val peakAfter: Int?,
    val lastDrop: Int?,
    val avgDrop: Int?,
    val segments: List<SegmentRecord>,
    val hrSamples: List<HrSample>,
)

class SessionModel(
    private val clockMs: () -> Long = System::currentTimeMillis,
) {
    companion object {
        const val TEMP_ALARM_C = 44.0f
        const val TEMP_REARM_C = 42.5f // TEMP_ALARM_C - 1.5, as on Garmin
        const val SAMPLE_EVERY_S = 5
        const val MAX_SAMPLES = 2880 // 4 h at 5 s
        const val HR_DROP_WINDOW_S = 300 // 5 min after leaving the sauna
    }

    var started: Boolean = false
        private set
    var running: Boolean = false
        private set
    var phase: Phase = Phase.BREAK
        private set
    var entries: Int = 0 // sauna entries so far
        private set
    var breaks: Int = 0
        private set

    var totalS: Int = 0
        private set
    var segmentS: Int = 0
        private set
    var saunaTotalS: Int = 0
        private set
    var breakTotalS: Int = 0
        private set
    var saunaLongestS: Int = 0
        private set
    var breakLongestS: Int = 0
        private set

    // Live readings (null = no sensor / no reading yet, never faked)
    var hr: Int? = null
        private set
    var brpm: Int? = null // no public live breathing API on Wear OS: stays null
        private set
    var tempC: Float? = null
        private set

    // Aggregates (sauna)
    private var saunaHrSum = 0
    private var saunaHrCount = 0
    var saunaHrMax: Int = 0
        private set
    private var saunaBrpmSum = 0
    private var saunaBrpmCount = 0
    var tempMaxC: Float? = null
        private set

    // Aggregates (break)
    var breakHrMin: Int? = null
        private set

    // Post-sauna recovery
    var sinceExitS: Int = -1 // seconds since last sauna exit, -1 = n/a
        private set
    var peakAfter: Int = 0
        private set
    private var hrAtWindowEnd: Int? = null
    var lastDrop: Int? = null
        private set
    private var dropSum = 0
    var dropCount: Int = 0
        private set

    private val _chartSamples = mutableListOf<ChartSample>()
    val chartSamples: List<ChartSample> get() = _chartSamples

    private val _segments = mutableListOf<SegmentRecord>()
    val segments: List<SegmentRecord> get() = _segments

    private val _hrSamples = mutableListOf<HrSample>()
    val hrSamples: List<HrSample> get() = _hrSamples

    var visitStartEpochMs: Long = 0
        private set
    private var segmentStartEpochMs: Long = 0
    private var tickCount = 0
    private var tempAlarmArmed = true

    val watchHot: Boolean get() = (tempC ?: Float.NEGATIVE_INFINITY) >= TEMP_ALARM_C
    val saunaAvgS: Int get() = if (entries > 0) saunaTotalS / entries else 0
    val breakAvgS: Int get() = if (breaks > 0) breakTotalS / breaks else 0
    val saunaHrAvg: Int? get() = if (saunaHrCount > 0) saunaHrSum / saunaHrCount else null
    val saunaBrpmAvg: Float?
        get() = if (saunaBrpmCount > 0) saunaBrpmSum.toFloat() / saunaBrpmCount else null
    val avgDrop: Int? get() = if (dropCount > 0) dropSum / dropCount else null

    /** Begin a visit. Opens with a break, exactly like the Garmin app. */
    fun startVisit() {
        reset()
        started = true
        running = true
        phase = Phase.BREAK
        breaks = 1
        segmentS = 0
        visitStartEpochMs = clockMs()
        segmentStartEpochMs = visitStartEpochMs
    }

    /**
     * The cabin-door toggle. Returns the phase entered, or null if the
     * visit is not running. Callers vibrate stronger entering the sauna.
     */
    fun togglePhase(): Phase? {
        if (!running) return null
        closeSegment(clockMs())
        if (phase == Phase.BREAK) {
            phase = Phase.SAUNA
            entries += 1
            // A break that ended early still yields a drop measurement.
            finishDrop()
        } else {
            phase = Phase.BREAK
            breaks += 1
            sinceExitS = 0
            peakAfter = hr ?: 0
            hrAtWindowEnd = null
        }
        segmentS = 0
        segmentStartEpochMs = clockMs()
        return phase
    }

    private fun closeSegment(endEpochMs: Long) {
        if (phase == Phase.SAUNA) {
            if (segmentS > saunaLongestS) saunaLongestS = segmentS
        } else {
            if (segmentS > breakLongestS) breakLongestS = segmentS
        }
        _segments += SegmentRecord(phase, segmentStartEpochMs, endEpochMs)
    }

    private fun finishDrop() {
        val currentHr = hr
        if (sinceExitS >= 0 && peakAfter > 0 && currentHr != null) {
            val endHr = hrAtWindowEnd ?: currentHr
            val drop = peakAfter - endHr
            lastDrop = drop
            dropSum += drop
            dropCount += 1
        }
        sinceExitS = -1
    }

    /**
     * One second of visit time. Live readings are updated even when not
     * running (so the start screen can show HR); aggregates only advance
     * while running. Returns true exactly on the tick the 44 C temperature
     * alarm fires (caller vibrates hard and shows WATCH HOT).
     */
    fun tick(hr: Int?, tempC: Float?, brpm: Int? = null): Boolean {
        this.hr = hr
        this.tempC = tempC
        if (brpm != null && brpm > 0) this.brpm = brpm // hold last good
        if (!running) return false

        tickCount += 1
        totalS += 1
        segmentS += 1
        if (phase == Phase.SAUNA) saunaTotalS += 1 else breakTotalS += 1

        if (hr != null) {
            _hrSamples += HrSample(clockMs(), hr)
            if (phase == Phase.SAUNA) {
                saunaHrSum += hr
                saunaHrCount += 1
                if (hr > saunaHrMax) saunaHrMax = hr
            } else {
                val min = breakHrMin
                if (min == null || hr < min) breakHrMin = hr
            }
            if (sinceExitS >= 0) {
                sinceExitS += 1
                if (hr > peakAfter) peakAfter = hr
                if (sinceExitS >= HR_DROP_WINDOW_S && hrAtWindowEnd == null) {
                    hrAtWindowEnd = hr
                    finishDrop()
                }
            }
        }
        if (phase == Phase.SAUNA && this.brpm != null) {
            saunaBrpmSum += this.brpm!!
            saunaBrpmCount += 1
        }

        var alarmFired = false
        if (tempC != null) {
            val max = tempMaxC
            if (max == null || tempC > max) tempMaxC = tempC
            if (tempAlarmArmed && tempC >= TEMP_ALARM_C) {
                tempAlarmArmed = false
                alarmFired = true
            } else if (!tempAlarmArmed && tempC < TEMP_REARM_C) {
                tempAlarmArmed = true
            }
        }

        if (tickCount % SAMPLE_EVERY_S == 0 && _chartSamples.size < MAX_SAMPLES) {
            _chartSamples += ChartSample(hr, tempC, phase)
        }
        return alarmFired
    }

    /** Stop pressed: freeze the timers, offer Save / Resume / Discard. */
    fun stopTimer() {
        running = false
    }

    fun resumeTimer() {
        if (started) running = true
    }

    /**
     * Finalise for saving: closes the open segment, settles the recovery
     * drop and the longest-segment stats, and returns the summary.
     * Does not reset; call [reset] once the save has been handed off.
     */
    fun finishForSave(): SessionSummary {
        val endMs = clockMs()
        finishDrop()
        if (started) closeSegment(endMs)
        running = false
        return SessionSummary(
            startEpochMs = visitStartEpochMs,
            endEpochMs = endMs,
            entries = entries,
            breaks = breaks,
            totalS = totalS,
            saunaTotalS = saunaTotalS,
            breakTotalS = breakTotalS,
            saunaLongestS = saunaLongestS,
            breakLongestS = breakLongestS,
            saunaHrAvg = saunaHrAvg,
            saunaHrMax = if (saunaHrMax > 0) saunaHrMax else null,
            saunaBrpmAvg = saunaBrpmAvg,
            tempMaxC = tempMaxC,
            breakHrMin = breakHrMin,
            peakAfter = if (peakAfter > 0) peakAfter else null,
            lastDrop = lastDrop,
            avgDrop = avgDrop,
            segments = _segments.toList(),
            hrSamples = _hrSamples.toList(),
        )
    }

    /** Back to a fresh, not-started state (after save or discard). */
    fun reset() {
        started = false
        running = false
        phase = Phase.BREAK
        entries = 0
        breaks = 0
        totalS = 0
        segmentS = 0
        saunaTotalS = 0
        breakTotalS = 0
        saunaLongestS = 0
        breakLongestS = 0
        hr = null
        brpm = null
        tempC = null
        saunaHrSum = 0
        saunaHrCount = 0
        saunaHrMax = 0
        saunaBrpmSum = 0
        saunaBrpmCount = 0
        tempMaxC = null
        breakHrMin = null
        sinceExitS = -1
        peakAfter = 0
        hrAtWindowEnd = null
        lastDrop = null
        dropSum = 0
        dropCount = 0
        _chartSamples.clear()
        _segments.clear()
        _hrSamples.clear()
        visitStartEpochMs = 0
        segmentStartEpochMs = 0
        tickCount = 0
        tempAlarmArmed = true
    }
}

/** m:ss, or h:mm:ss past an hour. Same as the Garmin fmtTime. */
fun fmtTime(totalSeconds: Int): String {
    val h = totalSeconds / 3600
    val m = (totalSeconds % 3600) / 60
    val s = totalSeconds % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
}

/** Missing sensor is "--", never 0. */
fun fmtNum(v: Int?): String = v?.toString() ?: "--"

/** Missing temperature is "--.-", never 0.0. */
fun fmtTemp(v: Float?): String = if (v == null) "--.-" else "%.1f".format(v)
