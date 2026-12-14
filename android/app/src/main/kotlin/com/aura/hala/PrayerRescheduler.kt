package com.aura.hala

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.text.format.DateFormat
import android.util.Log
import java.util.Date

/**
 * Re-arms the five prayer alarms from the real times Flutter saved in `aura_prayer_times`.
 * Plain function, no service: the boot receiver calls it straight away (a dataSync foreground
 * service cannot be started from a boot receiver on Android 15+, and the old 30 s timer could
 * be frozen before it ran). Blocking, so call it off the main thread.
 *
 * Never uses placeholder times: inaccurate placeholders caused a double adhan when a
 * placeholder fired after the real prayer had already played.
 */
object PrayerRescheduler {
    private const val TAG = "PrayerRescheduler"

    // Prayers as stored by Flutter's PrayerWidgetService (key, English name, Arabic name)
    private val PRAYERS = listOf(
        Triple("fajr_time",    "Fajr",    "الفجر"),
        Triple("dhuhr_time",   "Zuhr",    "الظهر"),
        Triple("asr_time",     "Asr",     "العصر"),
        Triple("maghrib_time", "Maghrib", "المغرب"),
        Triple("isha_time",    "Isha",    "العشاء")
    )

    /**
     * F58 (EMUI): the phone never delivers BOOT_COMPLETED to the app, but the launcher rebinds the home-screen
     * widgets after a boot and that calls the widget provider's `onUpdate`. The widgets call this: when a prayer
     * whose saved time is still ahead has no alarm registered (a reboot clears every alarm and PendingIntent),
     * re-arm from the saved times. Behind the F70 session gate. Cheap when nothing is missing (FLAG_NO_CREATE
     * lookups only); the re-arm itself runs on a worker thread and holds the receiver open through [pending].
     */
    fun rearmIfMissingAsync(context: Context, pending: BroadcastReceiver.PendingResult?, caller: String) {
        val app = context.applicationContext
        Thread {
            try {
                if (!SessionState.isSessionActive(app, caller)) return@Thread
                if (!alarmsMissing(app)) return@Thread
                Log.d(TAG, "⏰ [$caller] prayer alarms missing, re-arming from the saved times")
                rescheduleFromSavedTimes(app)
            } catch (e: Exception) {
                Log.e(TAG, "❌ [$caller] re-arm if missing failed: ${e.message}")
            } finally {
                pending?.finish()
            }
        }.start()
    }

    /** True when a prayer with a saved FUTURE time has no registered alarm. */
    private fun alarmsMissing(context: Context): Boolean {
        val prayerPrefs = context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        val future = ArrayList<Boolean>()
        val armed = ArrayList<Boolean>()
        for ((key, name, _) in PRAYERS) {
            val timeMs = prayerPrefs.getString(key, null)?.toLongOrNull() ?: 0L
            future.add(timeMs > now)
            armed.add(
                PendingIntent.getBroadcast(
                    context,
                    PrayerAlarmReceiver.getNotificationId(name),
                    Intent(context, PrayerAlarmReceiver::class.java),
                    PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
                ) != null
            )
        }
        return needsRearm(future, armed)
    }

    /** Pure rule: some prayer has a future time but no alarm. */
    internal fun needsRearm(future: List<Boolean>, armed: List<Boolean>): Boolean =
        future.indices.any { future[it] && !armed.getOrElse(it) { false } }

    /** Returns how many alarms were armed from the saved times (0 means the native recalc ran instead). */
    fun rescheduleFromSavedTimes(context: Context): Int {
        Log.d(TAG, "Rescheduling prayer alarms from saved real times")

        val prayerPrefs = context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()

        var scheduled = 0
        for ((key, name, nameAr) in PRAYERS) {
            val timeMs = prayerPrefs.getString(key, null)?.toLongOrNull() ?: continue
            if (timeMs <= now) {
                Log.d(TAG, "⏭️ [RESCHEDULE] $name already passed ($key), skipping")
                continue
            }
            PrayerAlarmReceiver.schedulePrayerAlarm(
                context, name, nameAr, timeMs,
                PrayerAlarmReceiver.getNotificationId(name)
            )
            Log.d(TAG, "✅ [RESCHEDULE] $name → ${DateFormat.format("HH:mm", Date(timeMs))}")
            scheduled++
        }

        if (scheduled == 0) {
            Log.w(TAG, "⚠️ [RESCHEDULE] No future times in cache — running native recalc")
            NativePrayerCalculator.calculateAndSave(context)
        } else {
            Log.d(TAG, "✅ [RESCHEDULE] Scheduled $scheduled prayer alarms from real times")
        }
        return scheduled
    }
}
