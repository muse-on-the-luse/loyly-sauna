package ch.loyly.sauna

import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.content.ContextCompat
import ch.loyly.sauna.model.ChartSample
import ch.loyly.sauna.model.Phase
import ch.loyly.sauna.model.SessionModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Immutable view of the session for Compose and the notification. */
data class SessionSnapshot(
    val started: Boolean = false,
    val running: Boolean = false,
    /** True between Stop and Save/Resume/Discard. */
    val stopped: Boolean = false,
    val phase: Phase = Phase.BREAK,
    val entries: Int = 0,
    val breaks: Int = 0,
    val totalS: Int = 0,
    val segmentS: Int = 0,
    val saunaTotalS: Int = 0,
    val breakTotalS: Int = 0,
    val saunaAvgS: Int = 0,
    val breakAvgS: Int = 0,
    val saunaLongestS: Int = 0,
    val breakLongestS: Int = 0,
    val hr: Int? = null,
    val brpm: Int? = null, // always null on Wear OS (no live API)
    val tempC: Float? = null,
    val tempSensorAvailable: Boolean = false,
    val watchHot: Boolean = false,
    val saunaHrAvg: Int? = null,
    val saunaHrMax: Int? = null,
    val saunaBrpmAvg: Float? = null,
    val tempMaxC: Float? = null,
    val breakHrMin: Int? = null,
    val peakAfter: Int? = null,
    val lastDrop: Int? = null,
    val avgDrop: Int? = null,
    val chartSamples: List<ChartSample> = emptyList(),
    /** Transient user-facing message (save result, HR unavailable, ...). */
    val message: String? = null,
)

/**
 * Owns the [SessionModel], the 1 Hz tick loop, Health Services heart
 * rate, the optional temperature sensor, and the foreground service.
 * A process-wide singleton so the activity and the service share one
 * session; if the process dies mid-visit the session is lost (the
 * foreground service + ongoing activity make that unlikely, and this is
 * the same trade-off most Wear OS exercise apps make in v1).
 */
object SessionController {

    private const val TAG = "LoylyController"

    private val model = SessionModel()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    private val _state = MutableStateFlow(SessionSnapshot())
    val state: StateFlow<SessionSnapshot> = _state.asStateFlow()

    private var appContext: Context? = null
    private var healthServices: HealthServicesManager? = null
    private var temperatureSensor: TemperatureSensor? = null

    @Volatile private var latestHr: Int? = null
    @Volatile private var latestTempC: Float? = null
    private var tickJob: Job? = null
    private var message: String? = null

    /** Probe sensors (no session yet) so the start screen can show HR/temp. */
    fun initialise(context: Context) {
        if (appContext != null) return
        appContext = context.applicationContext
        temperatureSensor = TemperatureSensor(context) { temp ->
            latestTempC = temp
            publish()
        }
        publish()
    }

    /** Whether a skin-temperature sensor exists (permission worth asking). */
    fun hasSkinTempSensor(context: Context): Boolean {
        initialise(context)
        return temperatureSensor?.isSkinSensor == true
    }

    fun startVisit(context: Context) {
        initialise(context)
        if (model.started) return
        message = null
        latestHr = null
        model.startVisit()
        Haptics.start(context)

        // Foreground service first: it keeps the process (and the
        // Health Services exercise) alive with the screen off.
        ContextCompat.startForegroundService(
            context, Intent(context, SessionService::class.java)
        )

        healthServices = HealthServicesManager(
            context = context.applicationContext,
            onHeartRate = { hr ->
                latestHr = hr
                publish()
            },
            onError = { error ->
                message = error
                publish()
            },
        ).also { it.start() }

        temperatureSensor?.start()
        startTicking()
        publish()
    }

    /** The one huge cabin-door button. */
    fun togglePhase(context: Context) {
        val entered = model.togglePhase() ?: return
        if (entered == Phase.SAUNA) Haptics.enterSauna(context)
        else Haptics.leaveSauna(context)
        publish()
    }

    fun stop() {
        if (!model.started || !model.running) return
        model.stopTimer()
        healthServices?.pause()
        publish()
    }

    fun resume() {
        if (!model.started || model.running) return
        model.resumeTimer()
        healthServices?.resume()
        publish()
    }

    /**
     * Save: finish the model, end the Health Services exercise, write
     * Health Connect + local JSON, stop the service, reset for the next
     * visit. [onDone] receives the user-facing result message.
     */
    fun save(context: Context, onDone: (String) -> Unit) {
        if (!model.started) return
        val summary = model.finishForSave()
        endSensorsAndService(context)
        scope.launch {
            val result = HealthConnectSaver.save(context.applicationContext, summary)
            withContext(Dispatchers.Main) {
                model.reset()
                message = result.message
                publish()
                onDone(result.message)
            }
        }
        publish()
    }

    fun discard(context: Context) {
        if (!model.started) return
        endSensorsAndService(context)
        model.reset()
        message = "Visit discarded."
        publish()
    }

    fun clearMessage() {
        message = null
        publish()
    }

    private fun endSensorsAndService(context: Context) {
        tickJob?.cancel()
        tickJob = null
        healthServices?.end()
        healthServices = null
        temperatureSensor?.stop()
        latestHr = null
        latestTempC = null
        context.stopService(Intent(context, SessionService::class.java))
    }

    private fun startTicking() {
        tickJob?.cancel()
        tickJob = scope.launch {
            while (true) {
                delay(1000)
                val alarmFired = model.tick(latestHr, latestTempC, brpm = null)
                if (alarmFired) {
                    appContext?.let { Haptics.tempAlarm(it) }
                }
                publish()
            }
        }
    }

    @Synchronized
    private fun publish() {
        _state.value = SessionSnapshot(
            started = model.started,
            running = model.running,
            stopped = model.started && !model.running,
            phase = model.phase,
            entries = model.entries,
            breaks = model.breaks,
            totalS = model.totalS,
            segmentS = model.segmentS,
            saunaTotalS = model.saunaTotalS,
            breakTotalS = model.breakTotalS,
            saunaAvgS = model.saunaAvgS,
            breakAvgS = model.breakAvgS,
            saunaLongestS = model.saunaLongestS,
            breakLongestS = model.breakLongestS,
            // Before a visit starts, show whatever the sensors report;
            // during a visit the model holds the live readings.
            hr = if (model.started) model.hr else latestHr,
            brpm = model.brpm,
            tempC = if (model.started) model.tempC else latestTempC,
            tempSensorAvailable = temperatureSensor?.available == true,
            watchHot = model.watchHot,
            saunaHrAvg = model.saunaHrAvg,
            saunaHrMax = if (model.saunaHrMax > 0) model.saunaHrMax else null,
            saunaBrpmAvg = model.saunaBrpmAvg,
            tempMaxC = model.tempMaxC,
            breakHrMin = model.breakHrMin,
            peakAfter = if (model.peakAfter > 0) model.peakAfter else null,
            lastDrop = model.lastDrop,
            avgDrop = model.avgDrop,
            chartSamples = model.chartSamples.toList(),
            message = message,
        )
    }

    init {
        Log.i(TAG, "SessionController ready")
    }
}
