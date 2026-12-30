package ch.loyly.sauna

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.wear.ongoing.OngoingActivity
import androidx.wear.ongoing.Status
import ch.loyly.sauna.model.Phase
import ch.loyly.sauna.model.fmtTime
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

/**
 * Foreground service (type "health") that keeps the visit running with
 * the screen off, plus an Ongoing Activity chip so the user can jump
 * back in from the watch face / recents. Started by
 * [SessionController.startVisit], stopped on Save/Discard.
 */
class SessionService : Service() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var observeJob: Job? = null
    private var lastNotificationText: String? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(NotificationManager::class.java)
        manager?.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Sauna visit",
                NotificationManager.IMPORTANCE_LOW,
            ).apply { description = "Shows the running Löyly visit" }
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val snapshot = SessionController.state.value
        val notification = buildNotification(snapshot)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        lastNotificationText = notificationText(snapshot)

        if (observeJob == null) {
            observeJob = scope.launch {
                SessionController.state.collectLatest { state ->
                    if (!state.started) return@collectLatest
                    // Update at most when the visible text changes
                    // (phase or whole minutes), not every second.
                    val text = notificationText(state)
                    if (text != lastNotificationText) {
                        lastNotificationText = text
                        getSystemService(NotificationManager::class.java)
                            ?.notify(NOTIFICATION_ID, buildNotification(state))
                    }
                }
            }
        }
        // If the system kills us, the in-memory session is gone anyway;
        // do not restart into a phantom visit.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        observeJob?.cancel()
        scope.cancel()
        super.onDestroy()
    }

    private fun notificationText(state: SessionSnapshot): String {
        val label = when {
            state.stopped -> "Paused"
            state.phase == Phase.SAUNA -> "SAUNA ${state.entries}"
            else -> "BREAK ${state.breaks}"
        }
        // Whole minutes only, so the notification does not churn each second.
        return "$label · ${fmtTime(state.segmentS / 60 * 60)} · total ${fmtTime(state.totalS / 60 * 60)}"
    }

    private fun buildNotification(state: SessionSnapshot): Notification {
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_launcher_foreground)
            .setContentTitle("Löyly")
            .setContentText(notificationText(state))
            .setContentIntent(openApp)
            .setOngoing(true)
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)

        // Ongoing Activity: chip on the watch face / in recents.
        val ongoingActivity = OngoingActivity.Builder(this, NOTIFICATION_ID, builder)
            .setStaticIcon(R.drawable.ic_launcher_foreground)
            .setTouchIntent(openApp)
            .setStatus(
                Status.Builder()
                    .addTemplate(notificationText(state))
                    .build()
            )
            .build()
        ongoingActivity.apply(this)
        return builder.build()
    }

    companion object {
        private const val CHANNEL_ID = "loyly_visit"
        private const val NOTIFICATION_ID = 1001
    }
}
