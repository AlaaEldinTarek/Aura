package com.aura.hala

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.text.format.DateFormat
import android.util.Log
import androidx.core.app.NotificationManagerCompat
import com.aura.hala.R
import java.util.Date

/**
 * Generic native delivery for Flutter-scheduled notifications (10-min
 * pre-prayer reminders, Wird reminders, daily task digest).
 *
 * Same rationale as TaskReminderReceiver: Huawei/EMUI silently drops
 * broadcasts to flutter_local_notifications' receiver, but delivers to
 * receivers in our own package. Dart computes the text and timing; this
 * receiver just posts what it is given, optionally re-arming itself every
 * 24h (the native equivalent of matchDateTimeComponents.time).
 *
 * When a prayer name is attached, the notification gets the two pre-prayer
 * actions: "Mark as Prayed" (writes prayer_status_{name}_{date} — synced to
 * Firestore on next app open, same mechanism as PrayerAlarmReceiver) and
 * "Remind Me Again" (re-posts 5 minutes before the prayer time).
 */
class NativeNotificationReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "NativeNotifReceiver"

        const val ACTION_MARK_PRAYED = "com.aura.hala.NATIVE_NOTIF_MARK_PRAYED"
        const val ACTION_REMIND_AGAIN = "com.aura.hala.NATIVE_NOTIF_REMIND_AGAIN"

        const val EXTRA_NOTIFICATION_ID = "notification_id"
        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
        const val EXTRA_CHANNEL_ID = "channel_id"
        const val EXTRA_CHANNEL_NAME = "channel_name"
        const val EXTRA_TAP_TAB = "tap_tab"
        const val EXTRA_REPEAT_DAILY = "repeat_daily"
        const val EXTRA_IS_ARABIC = "is_arabic"
        const val EXTRA_PRAYER_NAME = "prayer_name"
        const val EXTRA_PRAYER_TIME_MS = "prayer_time_ms"
        const val EXTRA_KIND = "kind"
        const val EXTRA_COUNT_A = "count_a"
        const val EXTRA_COUNT_B = "count_b"

        fun schedule(
            context: Context,
            notificationId: Int,
            title: String,
            body: String,
            channelId: String,
            channelName: String,
            triggerAtMs: Long,
            tapTab: Int,
            repeatDaily: Boolean,
            isArabic: Boolean,
            prayerName: String?,
            prayerTimeMs: Long,
            kind: String? = null,
            countA: Int = 0,
            countB: Int = 0
        ) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, NativeNotificationReceiver::class.java).apply {
                putExtra(EXTRA_NOTIFICATION_ID, notificationId)
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_BODY, body)
                putExtra(EXTRA_CHANNEL_ID, channelId)
                putExtra(EXTRA_CHANNEL_NAME, channelName)
                putExtra(EXTRA_TAP_TAB, tapTab)
                putExtra(EXTRA_REPEAT_DAILY, repeatDaily)
                putExtra(EXTRA_IS_ARABIC, isArabic)
                if (prayerName != null) putExtra(EXTRA_PRAYER_NAME, prayerName)
                putExtra(EXTRA_PRAYER_TIME_MS, prayerTimeMs)
                if (kind != null) putExtra(EXTRA_KIND, kind)
                putExtra(EXTRA_COUNT_A, countA)
                putExtra(EXTRA_COUNT_B, countB)
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context, notificationId, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
                } else {
                    alarmManager.setExact(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
                }
            } catch (e: SecurityException) {
                Log.e(TAG, "❌ Exact alarm not allowed for notification id=$notificationId: ${e.message}")
                return
            }
            Log.d(TAG, "⏰ Scheduled id=$notificationId ch=$channelId at ${DateFormat.format("MM-dd HH:mm", Date(triggerAtMs))} repeatDaily=$repeatDaily")
            // F59: remember it so the boot receiver can re-arm it (alarms are dropped on reboot)
            saveRecord(
                context, notificationId, title, body, channelId, channelName, triggerAtMs, tapTab, repeatDaily,
                isArabic, prayerName, prayerTimeMs, kind, countA, countB
            )
        }

        // --- F59: saved records, replayed after a reboot -------------------------------------------------------

        private const val RECORDS_PREFS = "aura_native_notif_records"

        private fun saveRecord(
            context: Context, notificationId: Int, title: String, body: String, channelId: String,
            channelName: String, triggerAtMs: Long, tapTab: Int, repeatDaily: Boolean, isArabic: Boolean,
            prayerName: String?, prayerTimeMs: Long, kind: String?, countA: Int, countB: Int
        ) {
            try {
                val json = org.json.JSONObject()
                    .put("title", title).put("body", body).put("channelId", channelId)
                    .put("channelName", channelName).put("triggerAtMs", triggerAtMs).put("tapTab", tapTab)
                    .put("repeatDaily", repeatDaily).put("isArabic", isArabic)
                    .put("prayerName", prayerName ?: org.json.JSONObject.NULL)
                    .put("prayerTimeMs", prayerTimeMs)
                    .put("kind", kind ?: org.json.JSONObject.NULL)
                    .put("countA", countA).put("countB", countB)
                context.getSharedPreferences(RECORDS_PREFS, Context.MODE_PRIVATE)
                    .edit().putString(notificationId.toString(), json.toString()).apply()
            } catch (e: Exception) {
                Log.e(TAG, "❌ [F59] could not save record id=$notificationId: ${e.message}")
            }
        }

        private fun removeRecord(context: Context, notificationId: Int) {
            context.getSharedPreferences(RECORDS_PREFS, Context.MODE_PRIVATE)
                .edit().remove(notificationId.toString()).apply()
        }

        /** Forget every saved record (logout cleanup, so a signed-out user's reminders cannot come back). */
        fun clearRecords(context: Context) {
            context.getSharedPreferences(RECORDS_PREFS, Context.MODE_PRIVATE).edit().clear().apply()
        }

        /**
         * Re-arm every saved alarm after a reboot. Repeating records past their time roll forward to the next future
         * time; one-shot records past their time are dropped. Returns the number re-armed.
         */
        fun replayAll(context: Context): Int {
            val prefs = context.getSharedPreferences(RECORDS_PREFS, Context.MODE_PRIVATE)
            val now = System.currentTimeMillis()
            var rearmed = 0
            for ((key, value) in prefs.all) {
                val id = key.toIntOrNull()
                try {
                    val j = org.json.JSONObject(value as String)
                    val triggerAt = j.getLong("triggerAtMs")
                    val repeat = j.getBoolean("repeatDaily")
                    val next = NativeNotifReplay.nextTrigger(triggerAt, repeat, now)
                    if (id == null || next == null) {
                        prefs.edit().remove(key).apply()
                        continue
                    }
                    val prayerTime = j.getLong("prayerTimeMs")
                    schedule(
                        context, id, j.getString("title"), j.getString("body"), j.getString("channelId"),
                        j.getString("channelName"), next, j.getInt("tapTab"), repeat, j.getBoolean("isArabic"),
                        if (j.isNull("prayerName")) null else j.getString("prayerName"),
                        if (prayerTime > 0L) prayerTime + (next - triggerAt) else 0L,
                        if (j.isNull("kind")) null else j.getString("kind"), j.getInt("countA"), j.getInt("countB")
                    )
                    rearmed++
                } catch (e: Exception) {
                    Log.e(TAG, "❌ [F59] could not replay record $key: ${e.message}")
                    prefs.edit().remove(key).apply()
                }
            }
            Log.d(TAG, "🔁 [F59] replayed $rearmed saved alarms after boot")
            return rearmed
        }

        /**
         * F70 cancel table (request code = notification id, no action): prayer notifications 1-6 and 5001-5006, the
         * daily task summary 3999 (its owner is this receiver, never the silent-restore alarm that shares the number),
         * the daily digest 4001, Wird reminders 5100-5119, and each one's "remind again" re-arm at id + 5000.
         */
        internal fun cancelSpecs(): List<CancelSpec> {
            val ids = (1..6).toList() + listOf(3999, 4001) + (5001..5006).toList() + (5100..5119).toList()
            val again = ids.map { NativeReminderCard.remindAgainNotificationId(it) }
            return (ids + again).distinct().map { CancelSpec(NativeNotificationReceiver::class.java, null, it) }
        }

        fun cancel(context: Context, notificationId: Int) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, NativeNotificationReceiver::class.java)
            val pendingIntent = PendingIntent.getBroadcast(
                context, notificationId, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager.cancel(pendingIntent)
            NotificationManagerCompat.from(context).cancel(notificationId)
            removeRecord(context, notificationId) // F59
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val notificationId = intent.getIntExtra(EXTRA_NOTIFICATION_ID, 0)
        val title = intent.getStringExtra(EXTRA_TITLE) ?: return
        val body = intent.getStringExtra(EXTRA_BODY) ?: ""
        val channelId = intent.getStringExtra(EXTRA_CHANNEL_ID) ?: "task_reminders"
        val channelName = intent.getStringExtra(EXTRA_CHANNEL_NAME) ?: "Reminders"
        val tapTab = intent.getIntExtra(EXTRA_TAP_TAB, 0)
        val repeatDaily = intent.getBooleanExtra(EXTRA_REPEAT_DAILY, false)
        val isArabic = intent.getBooleanExtra(EXTRA_IS_ARABIC, false)
        val prayerName = intent.getStringExtra(EXTRA_PRAYER_NAME)
        val prayerTimeMs = intent.getLongExtra(EXTRA_PRAYER_TIME_MS, 0L)
        // Absent on alarms armed before T4: the card then keeps the text Dart sent
        val kind = intent.getStringExtra(EXTRA_KIND)
        val countA = intent.getIntExtra(EXTRA_COUNT_A, 0)
        val countB = intent.getIntExtra(EXTRA_COUNT_B, 0)

        when (intent.action) {
            ACTION_MARK_PRAYED -> {
                if (prayerName != null) {
                    val prefs = context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
                    val dateMs = if (prayerTimeMs > 0L) prayerTimeMs else System.currentTimeMillis()
                    val prayerDate = DailySummaryReceiver.dateKey(java.util.Calendar.getInstance().apply { timeInMillis = dateMs })
                    prefs.edit().putString("prayer_status_${prayerName}_${prayerDate}", "on_time").apply()
                    Log.d(TAG, "✅ Marked $prayerName as prayed (syncs on next app open)")
                    DailySummaryCard.onTrackingChanged(context, DailySummaryReceiver.PRAYER_NAMES, prayerDate)
                }
                NotificationManagerCompat.from(context).cancel(notificationId)
                return
            }
            ACTION_REMIND_AGAIN -> {
                NotificationManagerCompat.from(context).cancel(notificationId)
                val fiveMinBefore = prayerTimeMs - 5 * 60 * 1000L
                if (fiveMinBefore > System.currentTimeMillis()) {
                    schedule(
                        context, NativeReminderCard.remindAgainNotificationId(notificationId), title,
                        NativeReminderCard.remindAgainBody(isArabic),
                        channelId, channelName, fiveMinBefore, tapTab,
                        repeatDaily = false, isArabic = isArabic,
                        prayerName = null, prayerTimeMs = 0L
                    )
                    Log.d(TAG, "🔁 Remind-again armed for $prayerName 5 min before prayer")
                } else {
                    Log.d(TAG, "⏭️ Remind-again skipped — less than 5 min to prayer")
                }
                return
            }
        }

        Log.d(TAG, "🔔 Fired id=$notificationId ch=$channelId")
        NativeReminderCard.ensureChannel(context, channelId, channelName)

        // Themed card (T4): app theme, button labels in the app language, ongoing with an end-of-day timeout.
        // Request codes, ids, channel and the tap route are unchanged.
        NativeReminderCard.show(
            context, notificationId, title, body, channelId, channelName, tapTab,
            isArabic, prayerName, prayerTimeMs, kind, countA, countB, null
        )

        // Native equivalent of matchDateTimeComponents.time — re-arm for tomorrow
        // with the same payload. Flutter refreshes text/times on each app open.
        if (repeatDaily) {
            schedule(
                context, notificationId, title, body, channelId, channelName,
                System.currentTimeMillis() + 24 * 60 * 60 * 1000L,
                tapTab, repeatDaily = true, isArabic = isArabic,
                prayerName = prayerName, prayerTimeMs = prayerTimeMs + 24 * 60 * 60 * 1000L,
                kind = kind, countA = countA, countB = countB
            )
        }
    }
}
