package app.airclone.airclone

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/// Foreground service held while transfers run. Android freezes (or kills)
/// cached background apps — and the bundled rclone engine is a child process
/// of this app — so without this, backgrounding the app stalls every
/// transfer. Type dataSync, with a live progress notification; started,
/// updated, and stopped from Dart over the airclone/native channel.
///
/// The channel and the notification are exposed on the companion so the
/// WorkManager worker (DueTasksWorker.kt) can promote ITSELF to the foreground
/// with the same look. It cannot start this service — Android 12+ forbids a
/// background start — but it can borrow the notification.
class TransferService : Service() {
    companion object {
        const val CHANNEL_ID = "transfers"
        const val NOTIFICATION_ID = 1001
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"

        /// Whether transfers are under way, as Dart last said. Not the same as
        /// [shown]: Android can refuse the service or end it early.
        @Volatile
        var wanted = false

        /// Whether the service is in the foreground with its notification.
        @Volatile
        private var shown = false

        /// Change the notification of the running service. False when it is not
        /// running.
        fun update(context: Context, title: String?, text: String?): Boolean {
            if (!shown) return false
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.notify(NOTIFICATION_ID, buildNotification(context, title ?: TITLE, text ?: ""))
            return true
        }

        private const val TITLE = "Transferring files"

        /// Idempotent: creating a channel that already exists is a no-op.
        fun ensureChannel(context: Context) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Transfers",
                    // Low importance: silent, no heads-up — it's a progress ticker.
                    NotificationManager.IMPORTANCE_LOW
                )
            )
        }

        fun buildNotification(context: Context, title: String, text: String): Notification {
            val tap = PendingIntent.getActivity(
                context,
                0,
                context.packageManager.getLaunchIntentForPackage(context.packageName),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            return Notification.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle(title)
                .setContentText(text)
                .setContentIntent(tap)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .build()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: TITLE
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: ""
        val notification = buildNotification(this, title, text)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            shown = true
        } catch (e: Exception) {
            // If the platform refuses the foreground promotion (e.g. the API 31+
            // background-start restriction races us here), bail out cleanly
            // instead of leaving a "started but never went foreground" service
            // that the system would ANR/kill a few seconds later.
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        shown = false
        super.onDestroy()
    }

    // Android 15+ caps a dataSync foreground service at ~6 cumulative hours per
    // day; when the cap is hit the system calls onTimeout and requires us to
    // stop within seconds. Comply (the transfer's rclone child keeps running,
    // just without the keep-alive) rather than eating an ANR / forced removal.
    // Both overloads exist as of the compile SDK; only the matching one fires
    // per device API level.
    override fun onTimeout(startId: Int) {
        shown = false
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        shown = false
        stopSelf()
    }
}
