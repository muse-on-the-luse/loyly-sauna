package ch.loyly.sauna

import android.content.Context
import android.util.Log
import androidx.health.services.client.ExerciseUpdateCallback
import androidx.health.services.client.HealthServices
import androidx.health.services.client.data.Availability
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.DataTypeAvailability
import androidx.health.services.client.data.ExerciseConfig
import androidx.health.services.client.data.ExerciseLapSummary
import androidx.health.services.client.data.ExerciseType
import androidx.health.services.client.data.ExerciseUpdate
import com.google.common.util.concurrent.ListenableFuture
import java.util.concurrent.Executors
import kotlin.math.roundToInt

/**
 * Live heart rate from Health Services (ExerciseClient), ~1 Hz during an
 * exercise session. ExerciseType.WORKOUT is the generic "other workout"
 * type: it keeps the HR sensor powered without GPS or auto-pause, which
 * is exactly what a sauna visit needs.
 *
 * There is no live breathing or temperature data type in Health Services,
 * so breathing stays "--" and temperature comes (optionally) from
 * [TemperatureSensor]. Nothing is invented.
 */
class HealthServicesManager(
    context: Context,
    private val onHeartRate: (Int?) -> Unit,
    private val onError: (String) -> Unit,
) : ExerciseUpdateCallback {

    private val exerciseClient = HealthServices.getClient(context).exerciseClient
    private val executor = Executors.newSingleThreadExecutor()

    @Volatile
    var exerciseRunning: Boolean = false
        private set

    fun start() {
        try {
            exerciseClient.setUpdateCallback(this)
            val config = ExerciseConfig.builder(ExerciseType.WORKOUT)
                .setDataTypes(setOf(DataType.HEART_RATE_BPM))
                .setIsAutoPauseAndResumeEnabled(false)
                .setIsGpsEnabled(false)
                .build()
            exerciseClient.startExerciseAsync(config).watch("startExercise") {
                exerciseRunning = true
            }
        } catch (e: Exception) {
            Log.w(TAG, "start failed", e)
            onError("Heart-rate session could not start")
            onHeartRate(null)
        }
    }

    fun pause() {
        if (!exerciseRunning) return
        exerciseClient.pauseExerciseAsync().watch("pauseExercise") { }
    }

    fun resume() {
        if (!exerciseRunning) return
        exerciseClient.resumeExerciseAsync().watch("resumeExercise") { }
    }

    fun end() {
        if (exerciseRunning) {
            exerciseClient.endExerciseAsync().watch("endExercise") { }
        }
        exerciseRunning = false
        try {
            exerciseClient.clearUpdateCallbackAsync(this)
        } catch (e: Exception) {
            Log.w(TAG, "clearUpdateCallback failed", e)
        }
        onHeartRate(null)
    }

    private fun ListenableFuture<Void>.watch(what: String, onSuccess: () -> Unit) {
        addListener(
            {
                try {
                    get()
                    onSuccess()
                } catch (e: Exception) {
                    // e.g. another exercise already running, HR permission
                    // denied, or the device does not support WORKOUT+HR.
                    // The visit timer/rounds keep working; HR shows "--".
                    Log.w(TAG, "$what failed", e)
                    if (what == "startExercise") {
                        onError("Heart rate unavailable on this watch")
                        onHeartRate(null)
                    }
                }
            },
            executor,
        )
    }

    // ---- ExerciseUpdateCallback ----

    override fun onRegistered() {
        Log.i(TAG, "exercise callback registered")
    }

    override fun onRegistrationFailed(throwable: Throwable) {
        Log.w(TAG, "exercise callback registration failed", throwable)
        onError("Heart rate unavailable on this watch")
        onHeartRate(null)
    }

    override fun onExerciseUpdateReceived(update: ExerciseUpdate) {
        val points = update.latestMetrics.getData(DataType.HEART_RATE_BPM)
        val bpm = points.lastOrNull()?.value?.roundToInt()
        // 0 / negative is "no reading", not a heart rate.
        onHeartRate(if (bpm != null && bpm > 0) bpm else null)
    }

    override fun onLapSummaryReceived(lapSummary: ExerciseLapSummary) {
        // Segments are tracked by SessionModel, not Health Services laps.
    }

    override fun onAvailabilityChanged(dataType: DataType<*, *>, availability: Availability) {
        if (dataType == DataType.HEART_RATE_BPM &&
            availability != DataTypeAvailability.AVAILABLE &&
            availability != DataTypeAvailability.ACQUIRING
        ) {
            onHeartRate(null)
        }
    }

    private companion object {
        const val TAG = "LoylyHealthServices"
    }
}
