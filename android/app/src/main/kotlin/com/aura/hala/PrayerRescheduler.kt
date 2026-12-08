package com.aura.hala

import android.content.Context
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
