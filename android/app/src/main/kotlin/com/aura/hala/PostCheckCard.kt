package com.aura.hala

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Android-side helpers shared by the post-prayer check notification (PrayerAlarmReceiver) and the tap popup
 * (PostCheckPopupActivity): same theme / language / layout / icon pick and the same action PendingIntents
 * (request codes notificationId+1..+4), so a popup button is exactly a notification button.
 * Spec: docs/designs/fix-post-check-remind-later.md (R1c, R1e).
 */
object PostCheckCard {
    private const val TAG = "PostCheckCard"

    /** Creates the post-check channel (IMPORTANCE_HIGH) if missing; safe to call every time. Importance cannot be raised later. */
    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(PostCheckActions.CHANNEL_ID) != null) return
            val ch = NotificationChannel(
                PostCheckActions.CHANNEL_ID, "Prayer Check", NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Asks if you prayed after prayer time passes"
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(ch)
            Log.d(TAG, "✅ [CHANNEL] ${PostCheckActions.CHANNEL_ID} created (importance high)")
        } catch (e: Exception) {
            Log.e(TAG, "❌ [CHANNEL] ${PostCheckActions.CHANNEL_ID} create failed: ${e.message}")
        }
    }

    fun isArabic(context: Context): Boolean = ThemedNotification.isArabic(context)

    /** App theme pick (the same rule as the foreground Next Prayer card); system follows the phone. */
    fun isDark(context: Context): Boolean = ThemedNotification.isDark(context)

    fun layoutId(dark: Boolean, isArabic: Boolean): Int = ThemedNotification.pickLayout(
        dark, isArabic,
        R.layout.notification_post_check, R.layout.notification_post_check_dark,
        R.layout.notification_post_check_rtl, R.layout.notification_post_check_dark_rtl
    )

    /** P2b card: plain LinearLayout like notification_actions*.xml, all four buttons, same view collapsed and expanded. */
    fun cardLayoutId(dark: Boolean, isArabic: Boolean): Int = ThemedNotification.pickLayout(
        dark, isArabic,
        R.layout.notification_post_check_card, R.layout.notification_post_check_card_dark,
        R.layout.notification_post_check_card_rtl, R.layout.notification_post_check_card_dark_rtl
    )

    private const val EXTRA_NAME = "aura_post_check_name"
    private const val EXTRA_NAME_AR = "aura_post_check_name_ar"
    private const val EXTRA_TIME = "aura_post_check_time"

    /**
     * Builds and posts the post-check card (id 6001-6006, channel post_prayer_check). P2b/P2c: ongoing, PRIORITY_MAX,
     * VISIBILITY_PUBLIC, plain LinearLayout (notification_actions style, shows on the EMUI lock screen), same view
     * collapsed and expanded, four buttons, auto-removed after [PostCheckActions.TIMEOUT_MS]. Category stays REMINDER
     * (ALARM would pass Do Not Disturb). Every button cancels the card (PrayerAlarmReceiver).
     *
     * [keepWhen] != null means a refresh of a card that is already showing: same id, no new sound or heads-up
     * (setOnlyAlertOnce), the original `when`, and only the REMAINING timeout.
     */
    fun show(context: Context, prayerName: String, prayerNameAr: String, prayerTime: Long, keepWhen: Long?) {
        // One card: while the permanent Aura card is running, the check is a row under Next Prayer inside it.
        val service = PrayerForegroundService.getInstance()
        if (service != null && keepWhen == null) {
            startMode(context, prayerName, prayerNameAr, prayerTime)
            service.refreshNotification()
            Log.d(TAG, "📋 [POST_CHECK] Row added to the Aura card for $prayerName")
            return
        }
        val isArabic = isArabic(context)
        val prayerLabel = if (isArabic) prayerNameAr else prayerName
        val title = PostCheckActions.question(prayerLabel, isArabic)
        val body = PostCheckActions.subtitle(isArabic)
        val notificationId = PrayerAlarmReceiver.getPostCheckNotificationId(prayerName)
        val nowMs = System.currentTimeMillis()
        val whenMs = keepWhen ?: nowMs
        val timeout = PostCheckActions.remainingTimeoutMs(whenMs, nowMs)
        if (timeout <= 0L) {
            NotificationManagerCompat.from(context).cancel(notificationId)
            Log.d(TAG, "📋 [POST_CHECK] refresh skipped for $prayerName: timeout already over, card removed")
            return
        }

        val view = RemoteViews(context.packageName, cardLayoutId(isDark(context), isArabic))
        view.setTextViewText(R.id.post_check_title, title)
        view.setTextViewText(R.id.post_check_body, body)
        ThemedNotification.iconBitmap(context, prayerName)?.let { view.setImageViewBitmap(R.id.post_check_icon, it) }
        for (spec in PostCheckActions.ALL) {
            val viewId = when (spec.key) {
                "done" -> R.id.btn_done
                "late" -> R.id.btn_late
                "missed" -> R.id.btn_missed
                else -> R.id.btn_remind_later
            }
            view.setTextViewText(viewId, PostCheckActions.label(spec, isArabic))
            view.setOnClickPendingIntent(viewId, actionPending(context, spec, prayerName, prayerNameAr, prayerTime))
        }

        val extras = Bundle().apply {
            putString(EXTRA_NAME, prayerName)
            putString(EXTRA_NAME_AR, prayerNameAr)
            putLong(EXTRA_TIME, prayerTime)
        }
        val builder = NotificationCompat.Builder(context, PostCheckActions.CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setCustomContentView(view)
            .setColor(ThemedNotification.cardColor(context))
            .setColorized(true)
            .setCustomBigContentView(view)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setWhen(whenMs)
            .setTimeoutAfter(timeout)
            .addExtras(extras)
            .setContentIntent(popupPending(context, prayerName, prayerNameAr, prayerTime))

        try {
            NotificationManagerCompat.from(context).notify(notificationId, builder.build())
            Log.d(TAG, "📋 [POST_CHECK] Notification ${if (keepWhen == null) "shown" else "refreshed"} for $prayerName")
        } catch (e: Exception) {
            Log.e(TAG, "❌ [POST_CHECK] Error showing notification: ${e.message}")
        }
    }

    /**
     * Theme or language changed in the app (the Dart side calls updatePrayerWidgets, which ends here): re-post every
     * post-check card that is on screen and has a different look from what the current theme/language would pick.
     * No new prefs key, channel or method. Cards that already look right are left alone.
     */
    fun refreshShowing(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val wanted = cardLayoutId(isDark(context), isArabic(context))
            for (sbn in nm.activeNotifications) {
                if (sbn.packageName != context.packageName || !PostCheckActions.isPostCheckId(sbn.id)) continue
                val n = sbn.notification
                if (n.contentView?.layoutId == wanted) continue
                val name = n.extras.getString(EXTRA_NAME) ?: continue
                val nameAr = n.extras.getString(EXTRA_NAME_AR) ?: name
                val time = n.extras.getLong(EXTRA_TIME)
                Log.d(TAG, "📋 [POST_CHECK] look changed, refreshing card ${sbn.id}")
                show(context, name, nameAr, time, n.`when`)
            }
        } catch (e: Exception) {
            Log.e(TAG, "❌ [POST_CHECK] refreshShowing failed: ${e.message}")
        }
    }

    // ── Post-check MODE of the one Aura card (PrayerForegroundService, id 9999) ─────────────────────────────
    private const val PREFS = "aura_prayer_times"
    private const val K_ACTIVE = "pc_mode_active"
    private const val K_PRAYER = "pc_mode_prayer"
    private const val K_PRAYER_AR = "pc_mode_prayer_ar"
    private const val K_TIME = "pc_mode_time"
    private const val K_START = "pc_mode_start"
    private const val K_ALERT = "pc_mode_alert_pending"

    data class Mode(
        val prayerName: String, val prayerNameAr: String, val prayerTime: Long,
        val startMs: Long, val alertPending: Boolean
    ) {
        val endMs: Long get() = startMs + PostCheckActions.TIMEOUT_MS
    }

    fun startMode(context: Context, prayerName: String, prayerNameAr: String, prayerTime: Long) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(K_ACTIVE, true)
            .putString(K_PRAYER, prayerName)
            .putString(K_PRAYER_AR, prayerNameAr)
            .putLong(K_TIME, prayerTime)
            .putLong(K_START, System.currentTimeMillis())
            .putBoolean(K_ALERT, true)
            .apply()
    }

    /** The current check row, or null when off or past its 30 minutes (which also switches it off). */
    fun activeMode(context: Context): Mode? {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean(K_ACTIVE, false)) return null
        val prayer = p.getString(K_PRAYER, null)
        val start = p.getLong(K_START, 0L)
        if (prayer == null || System.currentTimeMillis() >= start + PostCheckActions.TIMEOUT_MS) {
            p.edit().putBoolean(K_ACTIVE, false).apply()
            return null
        }
        return Mode(prayer, p.getString(K_PRAYER_AR, prayer) ?: prayer, p.getLong(K_TIME, 0L), start, p.getBoolean(K_ALERT, false))
    }

    fun markAlerted(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(K_ALERT, false).apply()
    }

    /** A button was pressed, or the check is no longer needed: the row goes, the card returns to what it was. */
    fun dismiss(context: Context, prayerName: String? = null) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(K_ACTIVE, false).apply()
        PrayerForegroundService.getInstance()?.refreshNotification()
        if (prayerName != null) {
            try {
                NotificationManagerCompat.from(context).cancel(PrayerAlarmReceiver.getPostCheckNotificationId(prayerName))
            } catch (e: Exception) {
                Log.w(TAG, "⚠️ [POST_CHECK] dismiss cancel failed: ${e.message}")
            }
        }
    }

    /** Milliseconds left of the "just arrived" period (0 when over). */
    fun featuredRemainingMs(mode: Mode): Long =
        maxOf(0L, mode.startMs + AzkarCard.FEATURED_MS - System.currentTimeMillis())

    /** Fills the check row of a stack layout (the row is <include>d, so its ids live in the same RemoteViews). */
    fun fillRow(context: Context, view: RemoteViews, mode: Mode) {
        val isArabic = isArabic(context)
        val label = if (isArabic) mode.prayerNameAr else mode.prayerName
        view.setTextViewText(R.id.post_check_title, PostCheckActions.question(label, isArabic))
        view.setTextViewText(R.id.post_check_body, PostCheckActions.subtitle(isArabic))
        ThemedNotification.iconBitmap(context, mode.prayerName)?.let { view.setImageViewBitmap(R.id.post_check_icon, it) }
        for (spec in PostCheckActions.ALL) {
            val viewId = when (spec.key) {
                "done" -> R.id.btn_done
                "late" -> R.id.btn_late
                "missed" -> R.id.btn_missed
                else -> R.id.btn_remind_later
            }
            view.setTextViewText(viewId, PostCheckActions.label(spec, isArabic))
            view.setOnClickPendingIntent(viewId, actionPending(context, spec, mode.prayerName, mode.prayerNameAr, mode.prayerTime))
        }
        view.setOnClickPendingIntent(R.id.post_check_root, popupPending(context, mode.prayerName, mode.prayerNameAr, mode.prayerTime))
    }

    /** The check row alone, for the collapsed card during the "just arrived" period. */
    fun collapsedRow(context: Context, mode: Mode): RemoteViews {
        val row = RemoteViews(
            context.packageName,
            ThemedNotification.pickLayout(
                isDark(context), isArabic(context),
                R.layout.notification_post_check_row, R.layout.notification_post_check_row_dark,
                R.layout.notification_post_check_row_rtl, R.layout.notification_post_check_row_dark_rtl
            )
        )
        fillRow(context, row, mode)
        // The collapsed card only has room for one line of content: the question shows, the buttons are one tap away.
        // The subtitle is dropped too: on Android 16 its second line is cut (worse in Arabic).
        row.setViewVisibility(R.id.post_check_buttons, android.view.View.GONE)
        row.setViewVisibility(R.id.post_check_body, android.view.View.GONE)
        // Own card colour: EMUI ignores setColorized, so a transparent row is white-on-white in the heads-up.
        row.setInt(R.id.post_check_root, "setBackgroundColor", ThemedNotification.cardColor(context))
        return row
    }

    /** The action PendingIntent: broadcast to PrayerAlarmReceiver, request code notificationId + spec offset. */
    fun actionPending(
        context: Context,
        spec: PostCheckActions.Spec,
        prayerName: String,
        prayerNameAr: String,
        prayerTime: Long
    ): PendingIntent {
        val intent = Intent(context, PrayerAlarmReceiver::class.java).apply {
            action = spec.action
            putExtra(PrayerAlarmReceiver.EXTRA_PRAYER_NAME, prayerName)
            putExtra(PrayerAlarmReceiver.EXTRA_PRAYER_NAME_AR, prayerNameAr)
            putExtra(PrayerAlarmReceiver.EXTRA_PRAYER_TIME, prayerTime)
        }
        return PendingIntent.getBroadcast(
            context,
            PostCheckActions.requestCode(PrayerAlarmReceiver.getPostCheckNotificationId(prayerName), spec),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /** Tapping the card body opens the small popup (not MainActivity); request code notificationId + 5. */
    fun popupPending(context: Context, prayerName: String, prayerNameAr: String, prayerTime: Long): PendingIntent {
        val intent = Intent(context, PostCheckPopupActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra(PrayerAlarmReceiver.EXTRA_PRAYER_NAME, prayerName)
            putExtra(PrayerAlarmReceiver.EXTRA_PRAYER_NAME_AR, prayerNameAr)
            putExtra(PrayerAlarmReceiver.EXTRA_PRAYER_TIME, prayerTime)
        }
        return PendingIntent.getActivity(
            context,
            PostCheckActions.contentRequestCode(PrayerAlarmReceiver.getPostCheckNotificationId(prayerName)),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
