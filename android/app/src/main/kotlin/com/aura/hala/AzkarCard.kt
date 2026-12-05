package com.aura.hala

import android.app.PendingIntent
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Look of the post-prayer azkar notification (ids 9001-9006, channel `azkar_reminder`): a themed card with the prayer
 * icon, a title naming the prayer just finished, a calm body, the first dhikr, and one gold "Start azkar" button.
 * Follows the APP theme and language, text built here with Arabic digits, and re-applies both live while it shows.
 *
 * LOOK ONLY. The launch is untouched: [AzkarAlarmReceiver] still sets the full-screen intent, starts the activity
 * directly and keeps the content intent; the button here uses that same PendingIntent. Spec:
 * docs/designs/fix-themed-notifications.md (T6).
 */
object AzkarCard {
    private const val TAG = "AzkarAlarmReceiver"
    const val CHANNEL_ID = "azkar_reminder"

    /** Same value the receiver passes to setTimeoutAfter on the first post. */
    const val INITIAL_TIMEOUT_MS = 60_000L

    /** Full text on the lock screen (nothing private on this card). */
    const val VISIBILITY = NotificationCompat.VISIBILITY_PUBLIC

    /** The first item of the azkar screen for every prayer (see AzkarFullScreenActivity.buildAzkarList; a test guards drift). */
    const val FIRST_DHIKR_AR = "أَسْتَغْفِرُ اللَّهَ"
    const val FIRST_DHIKR_COUNT = 3

    private const val EXTRA_MARK = "aura_azkar_card"
    private const val EXTRA_PRAYER = "aura_azkar_card_prayer"
    private const val EXTRA_PRAYER_AR = "aura_azkar_card_prayer_ar"
    private const val EXTRA_POSTED_AT = "aura_azkar_card_posted_at"

    private val NOTIFICATION_IDS = 9001..9006

    private fun isZuhr(prayerName: String) = prayerName == "Dhuhr" || prayerName == "Zuhr"

    /** Prayer name as the app shows it: Zuhr on Fridays is Jumu'ah (CLAUDE.md display-name rule). */
    private fun prayerLabel(prayerName: String, prayerNameAr: String, isArabic: Boolean, isFriday: Boolean): String = when {
        isFriday && isZuhr(prayerName) -> if (isArabic) "الجمعة" else "Jumu'ah"
        isArabic -> prayerNameAr
        isZuhr(prayerName) -> "Zuhr"
        else -> prayerName
    }

    fun title(prayerName: String, prayerNameAr: String, isArabic: Boolean, isFriday: Boolean): String {
        val label = prayerLabel(prayerName, prayerNameAr, isArabic, isFriday)
        return if (isArabic) "أذكار بعد صلاة $label" else "Azkar after $label"
    }

    fun body(isArabic: Boolean): String =
        if (isArabic) "دقيقتان من الذكر بعد الصلاة 🤲" else "Two minutes of dhikr after prayer 🤲"

    fun startLabel(isArabic: Boolean): String = if (isArabic) "ابدأ الأذكار" else "Start azkar"

    fun firstDhikr(isArabic: Boolean): String {
        val count = if (isArabic) ThemedNotification.withArabicNumerals(FIRST_DHIKR_COUNT.toString()) else FIRST_DHIKR_COUNT.toString()
        return "$FIRST_DHIKR_AR ×$count"
    }

    /** A refresh keeps the original 60 s deadline: what is left of it, at least one second. */
    fun remainingTimeoutMs(postedAtMs: Long, nowMs: Long): Long = maxOf(1_000L, INITIAL_TIMEOUT_MS - (nowMs - postedAtMs))

    fun layoutId(dark: Boolean, isArabic: Boolean): Int = ThemedNotification.pickLayout(
        dark, isArabic,
        R.layout.notification_azkar, R.layout.notification_azkar_dark,
        R.layout.notification_azkar_rtl, R.layout.notification_azkar_dark_rtl
    )

    private fun isFriday(): Boolean =
        java.util.Calendar.getInstance().get(java.util.Calendar.DAY_OF_WEEK) == java.util.Calendar.FRIDAY

    /** The card's views. [startPending] is the receiver's own full-screen/content PendingIntent: no new action. */
    fun contentView(context: Context, prayerName: String, prayerNameAr: String, startPending: PendingIntent): RemoteViews {
        val isArabic = ThemedNotification.isArabic(context)
        val view = RemoteViews(context.packageName, layoutId(ThemedNotification.isDark(context), isArabic))
        view.setTextViewText(R.id.azkar_title, title(prayerName, prayerNameAr, isArabic, isFriday()))
        view.setTextViewText(R.id.azkar_body, body(isArabic))
        view.setTextViewText(R.id.azkar_dhikr, firstDhikr(isArabic))
        view.setTextViewText(R.id.btn_azkar_start, startLabel(isArabic))
        ThemedNotification.iconBitmap(context, prayerName)?.let { view.setImageViewBitmap(R.id.azkar_icon, it) }
        view.setOnClickPendingIntent(R.id.btn_azkar_start, startPending)
        return view
    }

    /**
     * The Next Prayer view [main] with the azkar row under it, as one card. The row keeps its look and Start
     * button but drops its own opaque background so it blends into the card.
     */
    fun stackLayoutId(dark: Boolean, isArabic: Boolean): Int = ThemedNotification.pickLayout(
        dark, isArabic,
        R.layout.notification_stack, R.layout.notification_stack_dark,
        R.layout.notification_stack_rtl, R.layout.notification_stack_dark_rtl
    )

    /** How long a new item stays on top of the collapsed card before Next Prayer returns. */
    const val FEATURED_MS = 30_000L

    /** Milliseconds left of the "just arrived" period (0 when over): the collapsed card shows the azkar row until then. */
    fun featuredRemainingMs(mode: Mode): Long =
        maxOf(0L, mode.endMs - MODE_DURATION_MS + FEATURED_MS - System.currentTimeMillis())

    /** The azkar row alone, for the collapsed card during the "just arrived" period (no opaque box of its own). */
    fun collapsedRow(context: Context, mode: Mode): RemoteViews {
        val pi = openPendingIntent(context, mode.prayerName, mode.prayerNameAr)
        val row = contentView(context, mode.prayerName, mode.prayerNameAr, pi)
        // Own card colour, not transparent: EMUI ignores setColorized and its heads-up/collapsed card is white.
        row.setInt(R.id.azkar_root, "setBackgroundColor", ThemedNotification.cardColor(context))
        // The collapsed card is only about one row tall: one subtitle line (a second line gets clipped on small screens).
        row.setInt(R.id.azkar_body, "setMaxLines", 1)
        return row
    }

    /** Fills the azkar row of a stack layout (the row is <include>d, so its ids live in the same RemoteViews). */
    fun fillRow(context: Context, view: RemoteViews, mode: Mode) {
        val isArabic = ThemedNotification.isArabic(context)
        val pi = openPendingIntent(context, mode.prayerName, mode.prayerNameAr)
        view.setTextViewText(R.id.azkar_title, title(mode.prayerName, mode.prayerNameAr, isArabic, isFriday()))
        view.setTextViewText(R.id.azkar_body, body(isArabic))
        view.setTextViewText(R.id.azkar_dhikr, firstDhikr(isArabic))
        view.setTextViewText(R.id.btn_azkar_start, startLabel(isArabic))
        ThemedNotification.iconBitmap(context, mode.prayerName)?.let { view.setImageViewBitmap(R.id.azkar_icon, it) }
        view.setOnClickPendingIntent(R.id.btn_azkar_start, pi)
        // The row blends into the card instead of keeping its own opaque box.
        view.setInt(R.id.azkar_root, "setBackgroundColor", android.graphics.Color.TRANSPARENT)
    }

    /** Extras that let a theme/language refresh rebuild the card. */
    fun extras(prayerName: String, prayerNameAr: String, postedAtMs: Long): Bundle = Bundle().apply {
        putBoolean(EXTRA_MARK, true)
        putString(EXTRA_PRAYER, prayerName)
        putString(EXTRA_PRAYER_AR, prayerNameAr)
        putLong(EXTRA_POSTED_AT, postedAtMs)
    }

    // ── Azkar MODE of the one Aura card (PrayerForegroundService, id 9999) ───────────────────────────────────
    // Instead of a second notification, the Next Prayer card switches to the azkar look for 10 minutes, then back.
    private const val PREFS = "aura_prayer_times"
    private const val K_ACTIVE = "azkar_mode_active"
    private const val K_PRAYER = "azkar_mode_prayer"
    private const val K_PRAYER_AR = "azkar_mode_prayer_ar"
    private const val K_END = "azkar_mode_end"
    private const val K_ALERT = "azkar_mode_alert_pending"
    const val MODE_DURATION_MS = 10 * 60 * 1000L

    data class Mode(val prayerName: String, val prayerNameAr: String, val endMs: Long, val alertPending: Boolean)

    /** Turn the one card into the azkar card. [alertPending]: the first post pops up and carries the full-screen intent. */
    fun startMode(context: Context, prayerName: String, prayerNameAr: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(K_ACTIVE, true)
            .putString(K_PRAYER, prayerName)
            .putString(K_PRAYER_AR, prayerNameAr)
            .putLong(K_END, System.currentTimeMillis() + MODE_DURATION_MS)
            .putBoolean(K_ALERT, true)
            .apply()
    }

    /** The current azkar mode, or null when off or past its 10 minutes (which also switches it off). */
    fun activeMode(context: Context): Mode? {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean(K_ACTIVE, false)) return null
        val end = p.getLong(K_END, 0L)
        val prayer = p.getString(K_PRAYER, null)
        if (prayer == null || System.currentTimeMillis() >= end) {
            p.edit().putBoolean(K_ACTIVE, false).apply()
            return null
        }
        return Mode(prayer, p.getString(K_PRAYER_AR, prayer) ?: prayer, end, p.getBoolean(K_ALERT, false))
    }

    /** Called once the alerting post has been built, so every later refresh is quiet. */
    fun markAlerted(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(K_ALERT, false).apply()
    }

    fun endMode(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(K_ACTIVE, false).apply()
    }

    /** Low-importance channel: refreshes of the azkar mode never pop up again. */
    fun ensureQuietChannel(context: Context): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            if (nm.getNotificationChannel(QUIET_CHANNEL_ID) == null) {
                nm.createNotificationChannel(
                    android.app.NotificationChannel(QUIET_CHANNEL_ID, "Post-Prayer Azkar (open)", android.app.NotificationManager.IMPORTANCE_LOW)
                        .apply { setShowBadge(false) }
                )
            }
        }
        return QUIET_CHANNEL_ID
    }

    /** Opens the azkar screen; the same PendingIntent the receiver uses. */
    fun openPendingIntent(context: Context, prayerName: String, prayerNameAr: String): PendingIntent =
        PendingIntent.getActivity(
            context,
            AzkarAlarmReceiver.getAzkarRequestCode(prayerName),
            AzkarFullScreenActivity.getIntent(context, prayerName, prayerNameAr),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    /** Close the azkar state: the one card goes back to Next Prayer; also closes a separate fallback notification. */
    fun dismiss(context: Context, id: Int) {
        endMode(context)
        PrayerForegroundService.getInstance()?.refreshNotification()
        AzkarNotificationService.stop(context)
        try {
            NotificationManagerCompat.from(context).cancel(id)
        } catch (e: Exception) {
            Log.w(TAG, "⚠️ [AZKAR] dismiss failed: ${e.message}")
        }
    }

    private const val QUIET_CHANNEL_ID = "azkar_reminder_quiet"

    /**
     * The azkar screen is open, so the heads-up pop-up on top of it only gets in the way (a full-screen-intent
     * notification keeps its heads-up pinned). Move the card to a low-importance channel: the pop-up goes away, the
     * card stays in the shade, same dark look, same id (the foreground-service flag is kept on an update).
     */
    fun hideHeadsUp(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        // The one Aura card: its alert is already marked done, so a refresh re-posts it quietly (pop-up goes away).
        if (activeMode(context) != null) PrayerForegroundService.getInstance()?.refreshNotification()
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            if (nm.getNotificationChannel(QUIET_CHANNEL_ID) == null) {
                nm.createNotificationChannel(
                    android.app.NotificationChannel(QUIET_CHANNEL_ID, "Post-Prayer Azkar (open)", android.app.NotificationManager.IMPORTANCE_LOW)
                        .apply { setShowBadge(false) }
                )
            }
            for (sbn in nm.activeNotifications) {
                if (sbn.packageName != context.packageName || sbn.id !in NOTIFICATION_IDS) continue
                val n = sbn.notification
                if (!n.extras.getBoolean(EXTRA_MARK, false) || n.channelId == QUIET_CHANNEL_ID) continue
                val prayerName = n.extras.getString(EXTRA_PRAYER) ?: continue
                val prayerNameAr = n.extras.getString(EXTRA_PRAYER_AR) ?: prayerName
                val postedAt = n.extras.getLong(EXTRA_POSTED_AT, System.currentTimeMillis())
                val pi = PendingIntent.getActivity(
                    context,
                    AzkarAlarmReceiver.getAzkarRequestCode(prayerName),
                    AzkarFullScreenActivity.getIntent(context, prayerName, prayerNameAr),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                val view = contentView(context, prayerName, prayerNameAr, pi)
                val isArabic = ThemedNotification.isArabic(context)
                val quiet = NotificationCompat.Builder(context, QUIET_CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_notification)
                    .setContentTitle(title(prayerName, prayerNameAr, isArabic, isFriday()))
                    .setContentText(body(isArabic))
                    .setCustomContentView(view)
                    .setColor(ThemedNotification.cardColor(context))
                    .setColorized(true)
                    .setCustomBigContentView(view)
                    .setPriority(NotificationCompat.PRIORITY_LOW)
                    .setCategory(NotificationCompat.CATEGORY_ALARM)
                    .setVisibility(VISIBILITY)
                    .setAutoCancel(true)
                    .setContentIntent(pi)
                    .setOnlyAlertOnce(true)
                    .setSilent(true)
                    .setWhen(n.`when`)
                    .addExtras(extras(prayerName, prayerNameAr, postedAt))
                    .build()
                NotificationManagerCompat.from(context).notify(sbn.id, quiet)
                Log.d(TAG, "🤲 [AZKAR] heads-up hidden while the azkar screen is open (${sbn.id})")
            }
        } catch (e: Exception) {
            Log.w(TAG, "⚠️ [AZKAR] hideHeadsUp failed: ${e.message}")
        }
    }

    /**
     * Theme or language changed in the app (ThemedNotification.refreshAll): re-post the azkar card if it is showing.
     * A refresh never sets the full-screen intent and never starts the activity: it only re-skins what is on screen
     * (same id, no new sound, original `when`, what is left of the 60 s timeout).
     */
    fun refreshShowing(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            val wanted = layoutId(ThemedNotification.isDark(context), ThemedNotification.isArabic(context))
            for (sbn in nm.activeNotifications) {
                if (sbn.packageName != context.packageName || sbn.id !in NOTIFICATION_IDS) continue
                val n = sbn.notification
                if (!n.extras.getBoolean(EXTRA_MARK, false)) continue
                if (n.contentView?.layoutId == wanted) continue
                val prayerName = n.extras.getString(EXTRA_PRAYER) ?: continue
                val prayerNameAr = n.extras.getString(EXTRA_PRAYER_AR) ?: prayerName
                val postedAt = n.extras.getLong(EXTRA_POSTED_AT, System.currentTimeMillis())
                Log.d(TAG, "🤲 [AZKAR] look changed, refreshing azkar card ${sbn.id}")
                // Same target and request code as the receiver, so this is the very same PendingIntent
                val pi = PendingIntent.getActivity(
                    context,
                    AzkarAlarmReceiver.getAzkarRequestCode(prayerName),
                    AzkarFullScreenActivity.getIntent(context, prayerName, prayerNameAr),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                val view = contentView(context, prayerName, prayerNameAr, pi)
                val isArabic = ThemedNotification.isArabic(context)
                val notif = NotificationCompat.Builder(context, CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_notification)
                    .setContentTitle(title(prayerName, prayerNameAr, isArabic, isFriday()))
                    .setContentText(body(isArabic))
                    .setCustomContentView(view)
                    .setColor(ThemedNotification.cardColor(context))
                    .setColorized(true)
                    .setCustomBigContentView(view)
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setCategory(NotificationCompat.CATEGORY_ALARM)
                    .setVisibility(VISIBILITY)
                    .setAutoCancel(true)
                    .setContentIntent(pi)
                    .setOnlyAlertOnce(true)
                    .setWhen(n.`when`)
                    .setTimeoutAfter(remainingTimeoutMs(postedAt, System.currentTimeMillis()))
                    .addExtras(extras(prayerName, prayerNameAr, postedAt))
                    .build()
                NotificationManagerCompat.from(context).notify(sbn.id, notif)
            }
        } catch (e: Exception) {
            Log.e(TAG, "❌ [AZKAR] refreshShowing failed: ${e.message}")
        }
    }
}
