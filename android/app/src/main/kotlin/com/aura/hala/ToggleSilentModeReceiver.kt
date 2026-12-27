package com.aura.hala

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.Log
import com.aura.hala.R

/**
 * BroadcastReceiver for handling silent mode actions from Adhan notification buttons
 * Actions: DISMISS_SILENT, EXTEND_SILENT
 */
class ToggleSilentModeReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "ToggleSilentMode"
        private const val PREFS_NAME = "aura_silent_mode"
        private const val KEY_SILENT_END_TIME = "silent_end_time"
        private const val KEY_IS_SILENT_ACTIVE = "is_silent_active"

        // Request code for silent OFF alarm
        private const val SILENT_OFF_REQUEST_CODE = 3999
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        val prayerName = intent.getStringExtra(PrayerAlarmReceiver.EXTRA_PRAYER_NAME) ?: "Prayer"
        val prayerNameAr = intent.getStringExtra(PrayerAlarmReceiver.EXTRA_PRAYER_NAME_AR) ?: prayerName

        Log.d(TAG, "═══════════════════════════════════════")
        Log.d(TAG, "🔕 Silent Mode action: $action for $prayerName")

        when (action) {
            "com.aura.hala.DISMISS_SILENT" -> {
                dismissSilentMode(context)
            }
            "com.aura.hala.EXTEND_SILENT" -> {
                extendSilentMode(context, prayerName, prayerNameAr)
            }
            else -> {
                Log.w(TAG, "Unknown action: $action")
            }
        }
    }

    /**
     * Dismiss silent mode immediately (restore ringer)
     */
    private fun dismissSilentMode(context: Context) {
        Log.d(TAG, "✋ Dismissing silent mode")

        val sharedPrefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val isSilentActive = sharedPrefs.getBoolean(KEY_IS_SILENT_ACTIVE, false)

        if (!isSilentActive) {
            Log.d(TAG, "⚠️ Silent mode is not active")
            return
        }

        // Vibrate before restoring ringer mode
        Log.d(TAG, "📳 Vibrating before restoring ringer mode...")
        vibrate(context)

        // Cancel the silent OFF alarm
        cancelSilentOffAlarm(context)

        // Restore ringer mode
        restoreRingerMode(context)

        // Mark silent mode as inactive
        sharedPrefs.edit().putBoolean(KEY_IS_SILENT_ACTIVE, false).apply()
        // Rebuild the foreground notification now so the vibration buttons go
        PrayerForegroundService.nudge()

        // Show toast
        val language = getLanguagePreference(context)
        val isArabic = language == "ar"
        val message = if (isArabic) {
            "تم إلغاء الوضع الصامت"
        } else {
            "Silent mode dismissed"
        }
        android.widget.Toast.makeText(context, message, android.widget.Toast.LENGTH_SHORT).show()

        Log.d(TAG, "✅ Silent mode dismissed")
    }

    /**
     * Vibrate device
     */
    private fun vibrate(context: Context) {
        try {
            val vibrator = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
                val vibratorManager = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as android.os.VibratorManager
                vibratorManager.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator
            }

            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                // Vibrate pattern: 200ms on, 100ms off, 200ms on
                vibrator.vibrate(
                    android.os.VibrationEffect.createWaveform(longArrayOf(0, 200, 100, 200), -1)
                )
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(longArrayOf(0, 200, 100, 200), -1)
            }
            Log.d(TAG, "✅ Vibration completed")
        } catch (e: Exception) {
            Log.e(TAG, "❌ Error vibrating: ${e.message}")
        }
    }

    /**
     * Keep Silent - permanently set to VIBRATE mode (no auto restore)
     * User must manually change ringer mode back
     */
    private fun extendSilentMode(context: Context, prayerName: String, prayerNameAr: String) {
        Log.d(TAG, "🔕 Keep Silent - setting permanent VIBRATE mode for $prayerName")

        val sharedPrefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

        // Cancel the silent OFF alarm (no automatic restore)
        cancelSilentOffAlarm(context)
        Log.d(TAG, "❌ Cancelled auto-restore alarm - will stay in VIBRATE until user changes it")

        // Set to VIBRATE mode permanently (not SILENT)
        // F76: not while DND is on (Focus Mode may have started since the adhan); the write would turn DND off
        val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try {
            if (SilentModeState.isDndOn(notificationManager.currentInterruptionFilter)) {
                Log.d(TAG, "⏭️ Do Not Disturb is on - ringer mode left unchanged")
            } else {
                audioManager.ringerMode = AudioManager.RINGER_MODE_VIBRATE
                Log.d(TAG, "📳 Set to VIBRATE mode (permanent)")
            }
        } catch (e: Exception) {
            Log.e(TAG, "❌ Error setting ringer mode: ${e.message}")
        }

        // Update silent end time to 0 (indicates permanent mode)
        sharedPrefs.edit().putLong(KEY_SILENT_END_TIME, 0).apply()
        // Rebuild the foreground notification now so the vibration buttons go
        PrayerForegroundService.nudge()

        // Show toast
        showKeepSilentToast(context)

        Log.d(TAG, "✅ Keep Silent activated - phone will vibrate until user changes ringer mode")
    }

    /**
     * Show toast when Keep Silent is activated (permanent vibrate mode)
     */
    private fun showKeepSilentToast(context: Context) {
        val language = getLanguagePreference(context)
        val isArabic = language == "ar"

        val message = if (isArabic) {
            "وضع اهتزاز دائم - غيّر الوضع يدوياً من الإعدادات"
        } else {
            "Permanent vibrate mode - Change manually from settings"
        }

        android.widget.Toast.makeText(context, message, android.widget.Toast.LENGTH_LONG).show()
    }

    private fun getLanguagePreference(context: Context): String {
        val sharedPrefs = context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        return sharedPrefs.getString("language", "en") ?: "en"
    }

    /**
     * Cancel silent OFF alarm
     */
    private fun cancelSilentOffAlarm(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        val silentOffIntent = Intent(context, SilentOffReceiver::class.java)
        val pendingIntentOff = PendingIntent.getBroadcast(
            context,
            SILENT_OFF_REQUEST_CODE,
            silentOffIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        alarmManager.cancel(pendingIntentOff)

        Log.d(TAG, "❌ Cancelled previous silent OFF alarm")
    }
}

/**
 * Receiver that turns OFF silent mode automatically after timer
 * This fires after 20 minutes to:
 * 1. Cancel the adhan notification
 * 2. Restore ringer mode to previous state
 */
class SilentOffReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "SilentOffReceiver"
    }

    override fun onReceive(context: Context, intent: Intent) {
        Log.d(TAG, "═══════════════════════════════════════")
        Log.d(TAG, "🔔 Silent OFF received (auto restore after 20 min)")

        // Cancel all prayer notifications
        cancelAllPrayerNotifications(context)

        // Restore ringer mode to previous state
        restoreRingerMode(context)

        // Mark silent mode as inactive
        val sharedPrefs = context.getSharedPreferences("aura_silent_mode", Context.MODE_PRIVATE)
        sharedPrefs.edit().putBoolean("is_silent_active", false).apply()

        // Clear adhan mode — foreground service goes back to normal countdown
        context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
            .edit().putBoolean("adhan_active", false).apply()
        // Rebuild the foreground notification now so the vibration buttons go
        PrayerForegroundService.nudge()
        Log.d(TAG, "✅ [ADHAN_STATE] Cleared — 20 min window ended")

        // Show toast to notify user
        val language = getLanguagePreference(context)
        val isArabic = language == "ar"
        val message = if (isArabic) {
            "انتهى وضع الاهتزاز - عودة للوضع الطبيعي"
        } else {
            "Vibrate mode ended - Sound restored"
        }
        android.widget.Toast.makeText(context, message, android.widget.Toast.LENGTH_SHORT).show()

        Log.d(TAG, "✅ Silent mode automatically restored, notifications cancelled")
    }

    /**
     * Cancel all prayer notifications
     */
    private fun cancelAllPrayerNotifications(context: Context) {
        val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        // Cancel each prayer notification
        for (prayer in listOf("Fajr", "Sunrise", "Zuhr", "Dhuhr", "Asr", "Maghrib", "Isha")) {
            val notificationId = PrayerAlarmReceiver.getNotificationId(prayer)
            notificationManager.cancel(notificationId)
        }

        Log.d(TAG, "✅ Cancelled all prayer notifications")
    }

    /**
     * Get language preference — Flutter writes it into aura_prayer_times
     * (aura_prefs never holds a language key)
     */
    private fun getLanguagePreference(context: Context): String {
        val sharedPrefs = context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        return sharedPrefs.getString("language", "en") ?: "en"
    }
}

/**
 * Helper function to restore ringer mode
 */
private fun restoreRingerMode(context: Context) {
    val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val sharedPrefs = context.getSharedPreferences("aura_silent_mode", Context.MODE_PRIVATE)

    val savedRingerMode = sharedPrefs.getInt("saved_ringer_mode", AudioManager.RINGER_MODE_NORMAL)
    try {
        // F51s: only undo the vibrate the prayer window set. If the phone is no longer in vibrate (Focus Mode
        // restored its own mode, or the user changed it), leave it alone.
        // F56: also skip while a Focus session is still running; it restores its own mode when it ends.
        val currentRingerMode = audioManager.ringerMode
        val focusPrefs = context.getSharedPreferences("aura_focus_state", Context.MODE_PRIVATE)
        val focusActive = SilentModeState.isFocusSessionActive(
            focusPrefs.getLong("started_at", 0L),
            focusPrefs.getInt("duration_minutes", 0),
            System.currentTimeMillis(),
        )
        if (!SilentModeState.shouldRestoreRingerMode(currentRingerMode, focusActive)) {
            Log.d("SilentOffReceiver", "⏭️ Restore of $savedRingerMode skipped (ringer mode $currentRingerMode, focus running: $focusActive)")
            return
        }
        audioManager.ringerMode = savedRingerMode
        Log.d("SilentOffReceiver", "🔊 Restored ringer mode to: $savedRingerMode")
    } catch (e: SecurityException) {
        Log.e("SilentOffReceiver", "❌ Restore failed (DND access missing): ${e.message}")
    } catch (e: Exception) {
        Log.e("SilentOffReceiver", "❌ Restore failed: ${e.message}")
    }
}
