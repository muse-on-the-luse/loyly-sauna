package ch.loyly.sauna

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/**
 * Vibration patterns, mirroring the Garmin duty-cycle/length pairs:
 * start 60%/200ms, entering sauna 100%/350ms (stronger), leaving 80%/250ms,
 * temperature alarm 3x 100%/400ms with 150ms gaps.
 */
object Haptics {
    fun start(context: Context) = vibrate(context, longArrayOf(0, 200), intArrayOf(0, 153))

    fun enterSauna(context: Context) = vibrate(context, longArrayOf(0, 350), intArrayOf(0, 255))

    fun leaveSauna(context: Context) = vibrate(context, longArrayOf(0, 250), intArrayOf(0, 204))

    fun tempAlarm(context: Context) = vibrate(
        context,
        longArrayOf(0, 400, 150, 400, 150, 400),
        intArrayOf(0, 255, 0, 255, 0, 255),
    )

    private fun vibrate(context: Context, timings: LongArray, amplitudes: IntArray) {
        val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)
                ?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        vibrator?.vibrate(VibrationEffect.createWaveform(timings, amplitudes, -1))
    }
}
