package ch.loyly.sauna

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.util.Log

/**
 * Optional live temperature, only where the watch genuinely exposes a
 * sensor to third-party apps. Health Services has no temperature data
 * type, so this probes SensorManager:
 *
 *  - TYPE_AMBIENT_TEMPERATURE (no permission needed), or
 *  - a vendor skin-temperature sensor (string type mentioning both
 *    "skin" and "temperature", e.g. on some Pixel watches), which may
 *    require the READ_SKIN_TEMPERATURE health permission.
 *
 * Samsung skin/ambient temperature is only available through the Samsung
 * Health Sensor SDK, which needs a Samsung partnership to distribute, so
 * it is deliberately not used. On watches with neither sensor this class
 * simply never reports a value and the UI shows "--.-" — the same
 * degradation the Garmin build ships for Forerunner 165/265.
 * A value is never fabricated.
 */
class TemperatureSensor(
    context: Context,
    private val onTemperature: (Float?) -> Unit,
) : SensorEventListener {

    private val sensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager

    /** The sensor we would listen to, or null if the watch exposes none. */
    val sensor: Sensor? = findSensor()

    /** True if [sensor] looks like a skin-temperature sensor (permission-gated). */
    val isSkinSensor: Boolean =
        sensor?.stringType?.lowercase()?.contains("skin") == true

    val available: Boolean get() = sensor != null

    private var listening = false

    private fun findSensor(): Sensor? {
        val sm = sensorManager ?: return null
        // Prefer a skin-temperature sensor (closest to the Garmin watch-case
        // reading); fall back to ambient temperature.
        val all = try {
            sm.getSensorList(Sensor.TYPE_ALL)
        } catch (e: Exception) {
            Log.w(TAG, "getSensorList failed", e)
            emptyList()
        }
        val skin = all.firstOrNull {
            val type = it.stringType?.lowercase() ?: ""
            "skin" in type && "temperature" in type
        }
        if (skin != null) return skin
        return sm.getDefaultSensor(Sensor.TYPE_AMBIENT_TEMPERATURE)
    }

    fun start() {
        val sm = sensorManager ?: return
        val s = sensor ?: return
        if (listening) return
        try {
            listening = sm.registerListener(this, s, SensorManager.SENSOR_DELAY_NORMAL)
            if (!listening) Log.w(TAG, "registerListener returned false for ${s.stringType}")
        } catch (e: SecurityException) {
            // Permission not granted for this sensor: degrade to "--.-".
            Log.w(TAG, "temperature sensor permission denied", e)
            listening = false
            onTemperature(null)
        }
    }

    fun stop() {
        if (listening) sensorManager?.unregisterListener(this)
        listening = false
    }

    override fun onSensorChanged(event: SensorEvent) {
        val value = event.values.firstOrNull() ?: return
        // Sanity range only; anything outside is a broken reading, not data.
        if (value in -10f..60f) onTemperature(value) else onTemperature(null)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        if (accuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) onTemperature(null)
    }

    private companion object {
        const val TAG = "LoylyTemp"
    }
}
