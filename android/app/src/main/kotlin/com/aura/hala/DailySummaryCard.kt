package com.aura.hala

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Daily prayer summary (id 7001, channel `prayer_tracking`) as a themed card: logo, title, body; tap opens Prayer
 * Tracking (unchanged). Follows the APP theme and language, and re-applies both live because the text is built here
 * from the stored count. Spec: docs/designs/fix-themed-notifications.md (T3).
 */
object DailySummaryCard {
    private const val TAG = "DailySummaryReceiver"
    const val NOTIFICATION_ID = 7001
    const val CHANNEL_ID = "prayer_tracking"

    private const val EXTRA_MARK = "aura_daily_summary_card"
    private const val EXTRA_COUNT = "aura_daily_summary_count"

    fun tapRequestCode(): Int = NOTIFICATION_ID

    /** Prayers (of [names]) that have no status yet; [isTracked] is "the prayer_status_{name}_{date} key exists". */
    fun untrackedNames(names: List<String>, isTracked: (String) -> Boolean): List<String> =
        names.filter { !isTracked(it) }

    /**
     * Ongoing (EMUI hid the dismissible card from the lock screen after an unlock, like the task card), so it must
     * go away by itself: at the end of the day, at least one minute from now. A tap or tracking all prayers removes it.
     */
    fun timeoutAfterMs(nowMs: Long, endOfDayMs: Long): Long = maxOf(60_000L, endOfDayMs - nowMs)

    private fun endOfToday(): Long = java.util.Calendar.getInstance().apply {
        set(java.util.Calendar.HOUR_OF_DAY, 23); set(java.util.Calendar.MINUTE, 59)
        set(java.util.Calendar.SECOND, 59); set(java.util.Calendar.MILLISECOND, 999)
    }.timeInMillis

    /** Full text on the lock screen too (owner decision, T3): the count is shown, no generic public version. */
    const val VISIBILITY = NotificationCompat.VISIBILITY_PUBLIC

    fun title(isArabic: Boolean): String = if (isArabic) "تذكير الصلاة اليومي" else "Daily Prayer Reminder"

    /** Arabic count goes through the Arabic numerals rule (CLAUDE.md); wording is unchanged from before T3. */
    fun body(count: Int, isArabic: Boolean): String =
        if (isArabic) {
            "لديك ${ThemedNotification.withArabicNumerals(count.toString())} ${if (count == 1) "صلاة" else "صلوات"} لم تُسجَّل اليوم"
        } else {
            "You have $count untracked ${if (count == 1) "prayer" else "prayers"} today"
        }

    fun layoutId(dark: Boolean, isArabic: Boolean): Int = ThemedNotification.pickLayout(
        dark, isArabic,
        R.layout.notification_daily_summary, R.layout.notification_daily_summary_dark,
        R.layout.notification_daily_summary_rtl, R.layout.notification_daily_summary_dark_rtl
    )

    // ── Daily-summary MODE of the one Aura card (PrayerForegroundService, id 9999) ──────────────────────────
    private const val PREFS = "aura_prayer_times"
    private const val K_ACTIVE = "ds_mode_active"
    private const val K_COUNT = "ds_mode_count"
    private const val K_START = "ds_mode_start"
    private const val K_END = "ds_mode_end"
    private const val K_ALERT = "ds_mode_alert_pending"

    data class RowMode(val count: Int, val startMs: Long, val endMs: Long, val alertPending: Boolean)

    fun startMode(context: Context, count: Int) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(K_ACTIVE, true)
            .putInt(K_COUNT, count)
            .putLong(K_START, System.currentTimeMillis())
            .putLong(K_END, endOfToday())
            .putBoolean(K_ALERT, true)
            .apply()
    }

    /** The current summary row, or null when off or past the end of the day (which also switches it off). */
    fun activeMode(context: Context): RowMode? {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean(K_ACTIVE, false)) return null
        val mode = RowMode(p.getInt(K_COUNT, 0), p.getLong(K_START, 0L), p.getLong(K_END, 0L), p.getBoolean(K_ALERT, false))
        if (mode.count <= 0 || System.currentTimeMillis() >= mode.endMs) {
            p.edit().putBoolean(K_ACTIVE, false).apply()
            return null
        }
        return mode
    }

    fun markAlerted(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(K_ALERT, false).apply()
    }

    /** All prayers tracked (or no longer needed): the row goes, the card returns to what it was. */
    fun dismissMode(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(K_ACTIVE, false).apply()
        PrayerForegroundService.getInstance()?.refreshNotification()
    }

    /** Milliseconds left of the "just arrived" period (0 when over). */
    fun featuredRemainingMs(mode: RowMode): Long =
        maxOf(0L, mode.startMs + AzkarCard.FEATURED_MS - System.currentTimeMillis())

    fun tapPending(context: Context): PendingIntent {
        val tapIntent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra("route", "/prayer_tracking")
        }
        return PendingIntent.getActivity(
            context, tapRequestCode(), tapIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /** Fills the summary row of a stack layout (the row is <include>d, so its ids live in the same RemoteViews). */
    fun fillRow(context: Context, view: RemoteViews, mode: RowMode) {
        val isArabic = ThemedNotification.isArabic(context)
        view.setTextViewText(R.id.daily_summary_title, title(isArabic))
        view.setTextViewText(R.id.daily_summary_body, body(mode.count, isArabic))
        ThemedNotification.iconBitmap(context, "Daily")?.let { view.setImageViewBitmap(R.id.daily_summary_icon, it) }
        view.setOnClickPendingIntent(R.id.daily_summary_root, tapPending(context))
    }

    /** The summary row alone, for the collapsed card during the "just arrived" period. */
    fun collapsedRow(context: Context, mode: RowMode): RemoteViews {
        val row = RemoteViews(
            context.packageName,
            ThemedNotification.pickLayout(
                ThemedNotification.isDark(context), ThemedNotification.isArabic(context),
                R.layout.notification_daily_summary_row, R.layout.notification_daily_summary_row_dark,
                R.layout.notification_daily_summary_row_rtl, R.layout.notification_daily_summary_row_dark_rtl
            )
        )
        fillRow(context, row, mode)
        // The collapsed card is only about one row tall: trim the vertical padding so the second line is not cut.
        val d = context.resources.displayMetrics.density
        row.setViewPadding(R.id.daily_summary_root, (16 * d).toInt(), (1 * d).toInt(), (16 * d).toInt(), (1 * d).toInt())
        // Own card colour: EMUI ignores setColorized, so a transparent row is white-on-white in the heads-up.
        row.setInt(R.id.daily_summary_root, "setBackgroundColor", ThemedNotification.cardColor(context))
        return row
    }

    /** [keepWhen] != null: refresh of a card that is showing (same id, no new sound, original `when`). */
    fun show(context: Context, count: Int, keepWhen: Long?) {
        // The one Aura card is running: the summary becomes a row of it (the standalone card stays as the fallback).
        val service = PrayerForegroundService.getInstance()
        if (service != null && keepWhen == null) {
            startMode(context, count)
            service.refreshNotification()
            return
        }
        val isArabic = ThemedNotification.isArabic(context)
        val dark = ThemedNotification.isDark(context)
        val titleText = title(isArabic)
        val bodyText = body(count, isArabic)

        val tapIntent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra("route", "/prayer_tracking")
        }
        val tapPending = PendingIntent.getActivity(
            context, tapRequestCode(), tapIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val view = RemoteViews(context.packageName, layoutId(dark, isArabic))
        view.setTextViewText(R.id.daily_summary_title, titleText)
        view.setTextViewText(R.id.daily_summary_body, bodyText)

        val extras = Bundle().apply {
            putBoolean(EXTRA_MARK, true)
            putInt(EXTRA_COUNT, count)
        }
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(titleText)
            .setContentText(bodyText)
            .setCustomContentView(view)
            .setColor(ThemedNotification.cardColor(context))
            .setColorized(true)
            .setCustomBigContentView(view)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(VISIBILITY)
            .setOngoing(true)
            .setAutoCancel(true)
            .setTimeoutAfter(timeoutAfterMs(System.currentTimeMillis(), endOfToday()))
            .setOnlyAlertOnce(keepWhen != null)
            .addExtras(extras)
            .setContentIntent(tapPending)
        if (keepWhen != null) builder.setWhen(keepWhen)

        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, builder.build())
            Log.d(TAG, "📅 Daily summary ${if (keepWhen == null) "shown" else "refreshed"}: $count untracked prayers")
        } catch (e: Exception) {
            Log.e(TAG, "❌ Failed to show daily summary: ${e.message}")
        }
    }

    /** Theme or language changed in the app (ThemedNotification.refreshAll): re-post the card if it is showing. */
    fun refreshShowing(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            val wanted = layoutId(ThemedNotification.isDark(context), ThemedNotification.isArabic(context))
            for (sbn in nm.activeNotifications) {
                if (sbn.packageName != context.packageName || sbn.id != NOTIFICATION_ID) continue
                val n = sbn.notification
                if (!n.extras.getBoolean(EXTRA_MARK, false)) continue
                if (n.contentView?.layoutId == wanted) continue
                Log.d(TAG, "📅 look changed, refreshing daily summary")
                show(context, n.extras.getInt(EXTRA_COUNT, 1), n.`when`)
            }
        } catch (e: Exception) {
            Log.e(TAG, "❌ refreshShowing failed: ${e.message}")
        }
    }

    /**
     * A prayer was tracked in the app (PrayerAlarmReceiver.markPrayerTracked, the native write of the status key):
     * if the card is showing, update its count from the stored statuses, or remove it when all five are tracked, so
     * it never keeps a wrong count.
     */
    fun onTrackingChanged(context: Context, prayerNames: List<String>, dateKey: String) {
        // Row of the one Aura card: recount from the stored statuses; no prayers left removes the row.
        val row = activeMode(context)
        if (row != null) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val left = untrackedNames(prayerNames) { prefs.contains("prayer_status_${it}_$dateKey") }.size
            if (left == 0) {
                dismissMode(context)
                Log.d(TAG, "📅 All prayers tracked, daily summary row removed")
            } else if (left != row.count) {
                prefs.edit().putInt(K_COUNT, left).apply()
                PrayerForegroundService.getInstance()?.refreshNotification()
            }
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            val showing = nm.activeNotifications.firstOrNull {
                it.packageName == context.packageName && it.id == NOTIFICATION_ID &&
                    it.notification.extras.getBoolean(EXTRA_MARK, false)
            } ?: return
            val prefs = context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
            val left = untrackedNames(prayerNames) { prefs.contains("prayer_status_${it}_$dateKey") }.size
            if (left == 0) {
                nm.cancel(NOTIFICATION_ID)
                Log.d(TAG, "📅 All prayers tracked, daily summary removed")
            } else if (left != showing.notification.extras.getInt(EXTRA_COUNT, -1)) {
                show(context, left, showing.notification.`when`)
            }
        } catch (e: Exception) {
            Log.e(TAG, "❌ onTrackingChanged failed: ${e.message}")
        }
    }
}
