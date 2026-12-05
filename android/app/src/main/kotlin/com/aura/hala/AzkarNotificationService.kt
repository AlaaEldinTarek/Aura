package com.aura.hala

import android.app.Notification
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.ServiceCompat

/**
 * Hosts the post-prayer azkar notification as a foreground-service notification. Android only paints the whole
 * card in the app colour (setColorized) for foreground-service notifications, which is what makes it look like the
 * Next Prayer card; and only the owning service can remove such a notification, so this service stops itself
 * after 10 minutes and the azkar screen stops it when all azkar are done or the screen is closed.
 */
class AzkarNotificationService : Service() {

    companion object {
        private const val TAG = "AzkarNotifService"
        private const val EXTRA_ID = "notif_id"
        private const val EXTRA_NOTIFICATION = "notification"
        const val AUTO_STOP_MS = 10 * 60 * 1000L

        /** Returns false when Android refused to start it (caller falls back to a normal notification). */
        fun start(context: Context, id: Int, notification: Notification): Boolean {
            return try {
                val intent = Intent(context, AzkarNotificationService::class.java)
                    .putExtra(EXTRA_ID, id)
                    .putExtra(EXTRA_NOTIFICATION, notification)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                else context.startService(intent)
                true
            } catch (e: Exception) {
                Log.w(TAG, "⚠️ Could not start azkar service: ${e.message}")
                false
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, AzkarNotificationService::class.java))
            } catch (e: Exception) {
                Log.w(TAG, "⚠️ Could not stop azkar service: ${e.message}")
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val autoStop = Runnable {
        Log.d(TAG, "⏱ Azkar notification closing after 10 minutes")
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val id = intent?.getIntExtra(EXTRA_ID, 0) ?: 0
        val notification: Notification? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
            intent?.getParcelableExtra(EXTRA_NOTIFICATION, Notification::class.java)
        else intent?.getParcelableExtra(EXTRA_NOTIFICATION)
        if (id == 0 || notification == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            // specialUse is an Android 14 type; on 10-13 the platform doesn't know it, so defer to the manifest type.
            val type = when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> ServiceInfo.FOREGROUND_SERVICE_TYPE_MANIFEST
                else -> 0
            }
            ServiceCompat.startForeground(this, id, notification, type)
        } catch (e: Exception) {
            Log.w(TAG, "⚠️ startForeground failed: ${e.message}")
            stopSelf()
            return START_NOT_STICKY
        }
        handler.removeCallbacks(autoStop)
        handler.postDelayed(autoStop, AUTO_STOP_MS)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(autoStop)
        super.onDestroy()
    }
}
