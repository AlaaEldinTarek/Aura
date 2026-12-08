package com.aura.hala

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import com.aura.hala.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Service that reschedules prayer time alarms
 * Runs in the background to calculate and schedule all prayer times
 */
class PrayerRescheduleService : Service() {

    companion object {
        private const val TAG = "PrayerRescheduleService"
        private const val NOTIFICATION_ID = 2000
        private const val CHANNEL_ID = "prayer_reschedule"
        private const val CHANNEL_NAME = "Prayer Reschedule"
    }

    private val serviceScope = CoroutineScope(Dispatchers.IO + Job())
    private var isRunning = false

    override fun onCreate() {
        super.onCreate()
        Log.d(TAG, "Service created")
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Log.d(TAG, "Service started")

        if (!isRunning) {
            isRunning = true
            startForeground(NOTIFICATION_ID, createNotification())

            serviceScope.launch {
                try {
                    rescheduleAllPrayers()
                    delay(1000) // Brief delay to ensure all alarms are set
                } finally {
                    stopSelf()
                    isRunning = false
                }
            }
        }

        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        super.onDestroy()
        Log.d(TAG, "Service destroyed")
    }

    private fun createNotificationChannel() {
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Reschedules prayer time notifications"
            }

            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun createNotification(): Notification {
        val intent = Intent(this, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val isArabic = ThemedNotification.isArabic(this)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(ServiceNotificationText.rescheduleTitle(isArabic))
            .setContentText(ServiceNotificationText.rescheduleBody(isArabic))
            .setSmallIcon(R.drawable.ic_notification)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .setContentIntent(pendingIntent)
            .build()
    }

    /**
     * Reschedule prayer alarms using real times saved by Flutter in aura_prayer_times (shared with the
     * boot receiver, see [PrayerRescheduler]). The "scheduled == 0" case runs the native recalc there.
     */
    private suspend fun rescheduleAllPrayers() {
        PrayerRescheduler.rescheduleFromSavedTimes(this)
    }
}
