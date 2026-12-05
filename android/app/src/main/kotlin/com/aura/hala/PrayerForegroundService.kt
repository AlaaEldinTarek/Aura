package com.aura.hala

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Typeface
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.widget.RemoteViews
import android.text.SpannableString
import android.text.Spanned
import android.text.style.StyleSpan
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.res.ResourcesCompat
import java.util.Date

class PrayerForegroundService : Service() {

    private val CHANNEL_ID = "prayer_foreground_channel_v4"
    // Use 9999 to avoid conflict with prayer alarm notifications (1001-1006)
    private val NOTIFICATION_ID = 9999
    private val UPDATE_INTERVAL = 60_000L // 60s — notification shows HH:MM, no need for per-second updates

    private var handler: Handler? = null
    private var updateRunnable: Runnable? = null
    // Switches the collapsed card back to Next Prayer once the 30 s "just arrived" period of a new item is over.
    private val featuredHandler = Handler(Looper.getMainLooper())
    private var featuredRunnable: Runnable? = null

    private var nextPrayerName: String? = null
    private var nextPrayerNameAr: String? = null
    private var nextPrayerTime: Long? = null
    private var currentLanguage: String = "en"
    private var isPrayerDataLoaded: Boolean = false
    private var isRecalculating: Boolean = false  // re-entrancy guard for native recalc

    // Store all prayer times to automatically move to next prayer
    private var prayerTimes: MutableMap<String, Long> = mutableMapOf()

    companion object {
        private const val TAG = "PrayerForegroundService"
        @Volatile
        private var instance: PrayerForegroundService? = null

        fun getInstance(): PrayerForegroundService? = instance

        // Set when the user explicitly stops the service so onDestroy/onTaskRemoved
        // don't auto-restart it. Cleared whenever the service is (re)started.
        private const val KEY_USER_STOPPED = "fg_user_stopped"

        fun startService(context: Context) {
            // Clear the user-stopped flag — we're intentionally (re)starting.
            context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
                .edit().putBoolean(KEY_USER_STOPPED, false).apply()
            val intent = Intent(context, PrayerForegroundService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stopService(context: Context) {
            // Remember this was a deliberate stop so the service stays stopped.
            context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
                .edit().putBoolean(KEY_USER_STOPPED, true).apply()
            val intent = Intent(context, PrayerForegroundService::class.java)
            context.stopService(intent)
        }

        // Re-tick the countdown loop right away — used when adhan mode just
        // activated and the loop may be mid-way through its 60 s sleep
        // PendingIntent request codes of the two vibration buttons
        private const val REQ_STOP_VIBRATION = 9101
        private const val REQ_KEEP_VIBRATION = 9102
        // PendingIntent request code of the service's own restart alarm (scheduleRestartIfNeeded)
        private const val REQ_RESTART = 1

        /**
         * The Stop / Keep Vibration buttons show only while the vibration window
         * runs: silent mode is active and its end time is set (Keep sets it to 0)
         * and has not passed yet.
         */
        fun vibrationButtonsVisible(isActive: Boolean, endTime: Long, now: Long): Boolean =
            isActive && endTime > 0 && now < endTime

        /**
         * Compact layout for the COLLAPSED notification (A34-1). The expanded
         * layouts are about 100 dp tall; a collapsed custom view gets about 64 dp
         * and the rest is cut off, so the collapsed card uses its own short one.
         */
        fun collapsedLayoutId(isDark: Boolean, isArabic: Boolean): Int = when {
            isDark && isArabic -> R.layout.notification_collapsed_dark_rtl
            isDark -> R.layout.notification_collapsed_dark
            isArabic -> R.layout.notification_collapsed_rtl
            else -> R.layout.notification_collapsed
        }

        /**
         * Only Android 12+ gets the compact collapsed card (owner decision 4, A34-1). Older phones
         * (nova 5T, API 29) keep the one full layout for both states, exactly as before.
         */
        fun useCompactCollapsed(sdkInt: Int): Boolean = sdkInt >= Build.VERSION_CODES.S

        fun nudge() {
            val svc = instance ?: return
            val h = svc.handler ?: return
            val r = svc.updateRunnable ?: return
            h.removeCallbacks(r)
            h.post(r)
        }

        fun isAutoStartAllowed(settingEnabled: Boolean, userStopped: Boolean): Boolean =
            settingEnabled && !userStopped

        /** F70 cancel table: the restart alarm armed by scheduleRestartIfNeeded (getService, request code 1, no action). */
        internal fun cancelSpecs(): List<CancelSpec> =
            listOf(CancelSpec(PrayerForegroundService::class.java, null, REQ_RESTART, CancelKind.SERVICE))

        fun startServiceIfAllowed(context: Context, reason: String): Boolean {
            // F70: no session (signed out, no guest) means the boot, recalc and refresh paths must not start the service
            if (!SessionState.isSessionActive(context, "fg_start:$reason")) {
                Log.d(TAG, "🔐 [SESSION] gate closed, service not started: $reason")
                return false
            }
            val settingEnabled = FlutterPrefs.getBoolean(context, "background_notification_enabled", true)
            if (!isAutoStartAllowed(settingEnabled, userStopped = false)) {
                Log.d(TAG, "⏭️ [FG_SERVICE] Auto-start skipped (background notification off): $reason")
                return false
            }
            startService(context)
            return true
        }

        fun requestFlutterUpdateStatic(context: Context) {
            Log.d(TAG, "🔄 [REFRESH] Recalculating prayer times natively...")
            val ok = NativePrayerCalculator.calculateAndSave(context)
            if (!ok) Log.w(TAG, "⚠️ [REFRESH] Native recalc skipped — will refresh on next app open")
        }

        // Update prayer times from Flutter (called via MethodChannel)
        fun updatePrayerTimes(
            context: Context,
            prayerTimesMap: Map<String, String>,
            nextPrayer: String?,
            nextPrayerAr: String?,
            nextTime: Long?,
            language: String
        ) {
            val prefs = context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
            val editor = prefs.edit()

            // Save all prayer times
            for ((key, value) in prayerTimesMap) {
                editor.putString(key, value)
            }

            // Save next prayer info
            if (nextPrayer != null) editor.putString("next_prayer_name", nextPrayer)
            if (nextPrayerAr != null) editor.putString("next_prayer_name_ar", nextPrayerAr)
            if (nextTime != null) editor.putString("next_prayer_time", nextTime.toString())
            editor.putString("language", language)

            editor.apply()

            val sortedKeys = prayerTimesMap.keys.sorted()
            Log.d(TAG, "🕌 [FG_SERVICE] Prayer time keys: $sortedKeys")
            Log.d(TAG, "Prayer times updated from Flutter: next prayer = $nextPrayer at $nextTime")
        }
    }

    /** Phone dark mode as last seen, to tell a real flip from other configuration changes. */
    private var lastNight = false

    /**
     * The phone's dark mode flipped while the app theme is "system": re-theme every themed notification at once.
     * Without this they only changed when the app was next opened and reloaded prayer times (a few seconds).
     */
    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        try {
            val night = (newConfig.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
                android.content.res.Configuration.UI_MODE_NIGHT_YES
            val themeMode = FlutterPrefs.getString(this, "theme_mode", "system")
            if (ThemedNotification.shouldRefreshOnNightChange(themeMode, lastNight, night)) {
                Log.d(TAG, "🌙 [THEME] phone night mode changed to $night, refreshing themed notifications")
                ThemedNotification.refreshAll(this)
            }
            lastNight = night
        } catch (e: Exception) {
            Log.e(TAG, "❌ [FG_SERVICE] onConfigurationChanged failed: ${e.message}")
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        lastNight = (resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
            android.content.res.Configuration.UI_MODE_NIGHT_YES
        createNotificationChannel()
        loadPrayerTimes()
        startForeground(NOTIFICATION_ID, createNotification())
        startCountdownUpdate()
        // Ensure the new-day prayer times are computed proactively at 00:05
        DailyRecalcReceiver.schedule(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            if (!SessionState.isSessionActive(this, "fg_sticky")) {
                Log.d(TAG, "🔐 [SESSION] gate closed, sticky recreation skipped")
                stopSelf()
                return START_NOT_STICKY
            }
            val settingEnabled = FlutterPrefs.getBoolean(this, "background_notification_enabled", true)
            val userStopped = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
                .getBoolean(KEY_USER_STOPPED, false)
            if (!isAutoStartAllowed(settingEnabled, userStopped)) {
                Log.d(TAG, "⏭️ [FG_SERVICE] Sticky recreation skipped (background notification off)")
                stopSelf()
                return START_NOT_STICKY
            }
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? {
        return null
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            // Only delete old channel if importance needs upgrading — skip if foreground service is active
            val existingChannel = manager.getNotificationChannel(CHANNEL_ID)
            if (existingChannel != null && existingChannel.importance < NotificationManager.IMPORTANCE_HIGH) {
                try {
                    manager.deleteNotificationChannel(CHANNEL_ID)
                } catch (_: SecurityException) {
                    // Can't delete while foreground service is using it — that's fine, keep existing
                }
            }

            val channel = NotificationChannel(
                CHANNEL_ID,
                "Prayer Times Service",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Shows next prayer countdown"
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(null, null)       // No sound — updates every second
                enableVibration(false)     // No vibration on updates
            }

            manager.createNotificationChannel(channel)
        }
    }

    private fun loadPrayerTimes() {
        val prefs = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        nextPrayerName = prefs.getString("next_prayer_name", null)
        nextPrayerNameAr = prefs.getString("next_prayer_name_ar", null)
        nextPrayerTime = prefs.getString("next_prayer_time", null)?.toLongOrNull()
        currentLanguage = prefs.getString("language", "en") ?: "en"

        // Mark as loaded only if we have valid prayer data
        isPrayerDataLoaded = (nextPrayerName != null && nextPrayerTime != null)

        if (!isPrayerDataLoaded) {
            Log.w(TAG, "⚠️ [LOAD] Prayer data not loaded yet, showing loading state")
        } else {
            Log.d(TAG, "✅ [LOAD] Prayer data loaded: next = $nextPrayerName at $nextPrayerTime")
        }

        // Get current date (LOCAL calendar day — epoch-day division compares UTC
        // days, which misses stale times between local midnight and UTC midnight)
        val currentDay = localDayKey(System.currentTimeMillis())
        var hasOldPrayerTimes = false

        // Load all prayer times for automatic transition
        val prayerNames = listOf("fajr_time", "sunrise_time", "dhuhr_time", "asr_time", "maghrib_time", "isha_time")
        for (prayerKey in prayerNames) {
            val timeStr = prefs.getString(prayerKey, null)
            if (timeStr != null) {
                val time = timeStr.toLongOrNull()
                if (time != null) {
                    val prayerDay = localDayKey(time)
                    // Flag as old if prayer time is from before today
                    if (prayerDay < currentDay) {
                        hasOldPrayerTimes = true
                        Log.w(TAG, "⚠️ Prayer time $prayerKey is from previous day ($prayerDay vs today $currentDay)")
                    }
                    prayerTimes[prayerKey] = time
                }
            }
        }

        // Recalculate natively when times are stale (old day) OR missing entirely
        // (e.g. first morning after install) — so the notification never sits on
        // "Loading prayer times..." waiting for the user to open the app.
        if (hasOldPrayerTimes) {
            Log.w(TAG, "Detected old prayer times — recalculating natively")
            prayerTimes.clear()
            isPrayerDataLoaded = false
        }
        if ((hasOldPrayerTimes || !isPrayerDataLoaded) && !isRecalculating) {
            isRecalculating = true
            requestFlutterUpdate()
            isRecalculating = false
        }

        Log.d(TAG, "Loaded prayer times: ${prayerTimes.size} prayers")
    }

    // Check if we need to move to next prayer (called every update cycle)
    private fun checkAndUpdateNextPrayer() {
        // Skip if prayer data not loaded yet
        if (!isPrayerDataLoaded || nextPrayerTime == null) {
            // Try reloading prayer times in case Flutter updated them
            if (!isPrayerDataLoaded) {
                loadPrayerTimes()
            }
            return
        }

        val now = System.currentTimeMillis()

        // If current prayer time has passed, find the next one
        if (nextPrayerTime!! < now) {
            Log.d(TAG, "Current prayer time has passed, reloading and finding next prayer...")

            // Reload prayer times from SharedPreferences to ensure fresh data
            loadPrayerTimes()

            // Find the next prayer based on current time
            val nextPrayer = findNextPrayer(now)
            if (nextPrayer != null) {
                nextPrayerName = nextPrayer.first
                nextPrayerNameAr = nextPrayer.second
                nextPrayerTime = nextPrayer.third

                // Save to prefs for persistence
                val prefs = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
                prefs.edit()
                    .putString("next_prayer_name", nextPrayerName)
                    .putString("next_prayer_name_ar", nextPrayerNameAr)
                    .putString("next_prayer_time", nextPrayerTime.toString())
                    .apply()

                Log.d(TAG, "✅ [UPDATE] Updated to next prayer: $nextPrayerName at $nextPrayerTime (${nextPrayerTime?.let { Date(it) }})")
            } else {
                Log.w(TAG, "⚠️ [UPDATE] No next prayer found - prayer times may be invalid")
            }
            return
        }

        // ── Self-heal next prayer ────────────────────────────────────────────
        // The block above only re-derives the next prayer once the stored time
        // has already passed. If a stale day-transition wrote "tomorrow Fajr"
        // while today's later prayers were still being computed, that future
        // time never trips the block and the notification stays stuck on Fajr
        // all day. So: if a SOONER upcoming prayer now exists in prefs, adopt it.
        // Reads prefs directly — no recalc side effects, safe to run each tick.
        val soonest = soonestUpcomingFromPrefs(now)
        if (soonest != null && soonest.third < nextPrayerTime!!) {
            nextPrayerName = soonest.first
            nextPrayerNameAr = soonest.second
            nextPrayerTime = soonest.third
            getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE).edit()
                .putString("next_prayer_name", nextPrayerName)
                .putString("next_prayer_name_ar", nextPrayerNameAr)
                .putString("next_prayer_time", nextPrayerTime.toString())
                .apply()
            Log.d(TAG, "🔧 [SELF-HEAL] Corrected stale next prayer → $nextPrayerName at $nextPrayerTime")
        }
    }

    // Cheapest soonest-upcoming lookup: reads the *_time keys straight from prefs
    // and returns the nearest future prayer, or null if none upcoming. Does NOT
    // trigger any recalculation (unlike findNextPrayer's all-passed fallback).
    private fun soonestUpcomingFromPrefs(now: Long): Triple<String, String, Long>? {
        val prefs = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        val order = listOf(
            Triple("Fajr", "الفجر", "fajr_time"),
            Triple("Sunrise", "الشروق", "sunrise_time"),
            Triple("Zuhr", "الظهر", "dhuhr_time"),
            Triple("Asr", "العصر", "asr_time"),
            Triple("Maghrib", "المغرب", "maghrib_time"),
            Triple("Isha", "العشاء", "isha_time")
        )
        var best: Triple<String, String, Long>? = null
        for (p in order) {
            val t = prefs.getString(p.third, null)?.toLongOrNull() ?: continue
            if (t > now && (best == null || t < best!!.third)) {
                best = Triple(p.first, p.second, t)
            }
        }
        return best
    }

    // Find the next prayer based on current time
    private fun findNextPrayer(currentTime: Long): Triple<String, String, Long>? {
        val prayerOrder = listOf(
            Triple("Fajr", "الفجر", "fajr_time"),
            Triple("Sunrise", "الشروق", "sunrise_time"),
            Triple("Zuhr", "الظهر", "dhuhr_time"),
            Triple("Asr", "العصر", "asr_time"),
            Triple("Maghrib", "المغرب", "maghrib_time"),
            Triple("Isha", "العشاء", "isha_time")
        )

        Log.d(TAG, "🔍 [FIND_NEXT] Current time: $currentTime (${Date(currentTime)})")

        // Find first prayer that hasn't passed yet
        for (prayer in prayerOrder) {
            val prayerTime = prayerTimes[prayer.third]
            if (prayerTime != null) {
                Log.d(TAG, "🔍 [FIND_NEXT] ${prayer.first}: $prayerTime (${Date(prayerTime)}) - isAfter: ${prayerTime > currentTime}")
                if (prayerTime > currentTime) {
                    Log.d(TAG, "✅ [FIND_NEXT] Found next prayer: ${prayer.first}")
                    return Triple(prayer.first, prayer.second, prayerTime)
                }
            } else {
                Log.d(TAG, "⚠️ [FIND_NEXT] ${prayer.first}: time is null")
            }
        }

        // All today's prayers have passed — request Flutter to push fresh prayer times
        // so the next update cycle gets tomorrow's correct data
        Log.w(TAG, "⚠️ [FIND_NEXT] All prayers passed — requesting Flutter refresh for new day")
        requestFlutterUpdate()

        // Return tomorrow's Fajr as a temporary placeholder until Flutter updates:
        // advance the stored Fajr in whole days until it lands in the future
        val fajrTime = prayerTimes["fajr_time"]
        if (fajrTime != null) {
            var tomorrowFajr = fajrTime
            while (tomorrowFajr <= currentTime) tomorrowFajr += 86400000L
            Log.d(TAG, "✅ [FIND_NEXT] Temporary: Fajr tomorrow at $tomorrowFajr (${Date(tomorrowFajr)})")
            return Triple("Fajr", "الفجر", tomorrowFajr)
        }

        Log.w(TAG, "❌ [FIND_NEXT] No prayer times available!")
        return null
    }

    private fun startCountdownUpdate() {
        handler = Handler(Looper.getMainLooper())

        updateRunnable = object : Runnable {
            override fun run() {
                updateNotification()
                // Adhan mode shows an "Iqama in Xm Ys" seconds countdown — tick
                // every second only during that window, once a minute otherwise
                val adhanActive = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
                    .getBoolean("adhan_active", false)
                handler?.postDelayed(this, if (adhanActive) 1_000L else UPDATE_INTERVAL)
            }
        }

        handler?.post(updateRunnable!!)
    }

    /**
     * Theme or language changed in the app (ThemedNotification.refreshAll, from the updatePrayerWidgets bridge):
     * rebuild the card now instead of waiting for the next 60 s tick. Same id, same builder, no new sound.
     */
    fun refreshNotification() {
        try {
            Log.d(TAG, "🔄 [FG_SERVICE] refreshNotification (theme/language)")
            updateNotification()
        } catch (e: Exception) {
            Log.e(TAG, "❌ [FG_SERVICE] refreshNotification failed: ${e.message}")
        }
    }

    private fun updateNotification() {
        // Check if we need to move to next prayer before updating notification
        checkAndUpdateNextPrayer()

        // Reload language from SharedPreferences to get latest preference
        val prefs = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        currentLanguage = prefs.getString("language", "en") ?: "en"

        val notification = createNotification()
        val manager = NotificationManagerCompat.from(this)
        manager.notify(NOTIFICATION_ID, notification)
    }

    private fun createNotification(): Notification {
        val intent = Intent(this, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            this, 0, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        // Same colour as the custom layer's background (bg_notification[_dark]),
        // so the card around the layer is not the system's own colour.
        val cardColor = if (isDarkTheme()) 0xFF1A1B1E.toInt() else 0xFFFFF8EB.toInt()
        val isArabic = currentLanguage == "ar"

        // Azkar row: while it is active the Next Prayer card shows it underneath (one card, a list of items).
        // The first post alerts (pop-up + full-screen intent) on the azkar channel; later refreshes are quiet.
        val azkarMode = AzkarCard.activeMode(this)
        // Post-prayer check row ("Did you pray?"): same card, same rules.
        val checkMode = PostCheckCard.activeMode(this)
        // Jumu'ah row (Friday reminder with the live countdown to Zuhr): same card, same rules.
        val jumuahMode = JumuahCard.activeMode(this)
        // Daily summary row ("N untracked prayers today"): same card, same rules.
        val summaryMode = DailySummaryCard.activeMode(this)
        val channelForPost = when {
            azkarMode == null && checkMode == null && jumuahMode == null && summaryMode == null -> CHANNEL_ID
            summaryMode?.alertPending == true && azkarMode?.alertPending != true && checkMode?.alertPending != true &&
                jumuahMode?.alertPending != true -> DailySummaryCard.CHANNEL_ID
            azkarMode?.alertPending == true -> AzkarCard.CHANNEL_ID
            checkMode?.alertPending == true -> { PostCheckCard.ensureChannel(this); PostCheckActions.CHANNEL_ID }
            jumuahMode?.alertPending == true -> { JumuahCard.ensureChannel(this); JumuahCard.CHANNEL_ID }
            else -> AzkarCard.ensureQuietChannel(this)
        }

        val notificationBuilder = NotificationCompat.Builder(this, channelForPost)
            .setSmallIcon(R.drawable.ic_notification)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pendingIntent)
            .setColor(cardColor)
            .setColorized(true)
            .setShowWhen(false)

        // Check if adhan is currently active
        val adhanPrefs = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        val adhanActive = adhanPrefs.getBoolean("adhan_active", false)
        val adhanEndTime = adhanPrefs.getLong("adhan_end_time", 0L)
        val adhanIqamaTime = adhanPrefs.getLong("adhan_iqama_time", 0L)
        val adhanPrayerName = adhanPrefs.getString("adhan_prayer_name", null)
        val adhanPrayerNameAr = adhanPrefs.getString("adhan_prayer_name_ar", null)
        val now = System.currentTimeMillis()

        // Check reminder mode
        val reminderActive = adhanPrefs.getBoolean("reminder_active", false)
        val reminderPrayerName = adhanPrefs.getString("reminder_prayer_name", null)
        val reminderPrayerNameAr = adhanPrefs.getString("reminder_prayer_name_ar", null)
        val reminderPrayerTime = adhanPrefs.getLong("reminder_prayer_time", 0L)

        // Auto-clear reminder if prayer time has passed (switch to adhan/normal)
        if (reminderActive && reminderPrayerTime > 0 && now >= reminderPrayerTime) {
            adhanPrefs.edit().putBoolean("reminder_active", false).apply()
            Log.d(TAG, "✅ [REMINDER_STATE] Cleared — prayer time reached")
        }

        val reminderStillActive = adhanPrefs.getBoolean("reminder_active", false)

        if (adhanActive && adhanEndTime > 0 && now < adhanEndTime && adhanPrayerName != null) {
            // ── ADHAN MODE ────────────────────────────────────────────────
            showAdhanModeNotification(
                notificationBuilder, isArabic, now,
                adhanPrayerName, adhanPrayerNameAr ?: adhanPrayerName,
                adhanIqamaTime, adhanEndTime
            )
        } else if (reminderStillActive && reminderPrayerName != null) {
            // Auto-clear adhan state when 20 min window passes
            if (adhanActive) {
                adhanPrefs.edit().putBoolean("adhan_active", false).apply()
                Log.d(TAG, "✅ [ADHAN_STATE] Cleared — 20 min window passed")
            }

            // ── REMINDER MODE ─────────────────────────────────────────────
            showReminderModeNotification(
                notificationBuilder, isArabic, now,
                reminderPrayerName, reminderPrayerNameAr ?: reminderPrayerName,
                reminderPrayerTime
            )
        } else {
            // Auto-clear adhan state when 20 min window passes
            if (adhanActive) {
                adhanPrefs.edit().putBoolean("adhan_active", false).apply()
                Log.d(TAG, "✅ [ADHAN_STATE] Cleared — 20 min window passed")
            }

            // ── NORMAL MODE ───────────────────────────────────────────────
            if (!isPrayerDataLoaded || nextPrayerName == null) {
                val loadingTitle = if (isArabic) "جاري تحميل مواقيت الصلاة..." else "Loading prayer times..."
                notificationBuilder.setContentTitle(loadingTitle).setContentText("🕌 Aura App")
            } else {
                val (_, timeString) = calculateTimeRemaining()
                val nextPrayerText = if (isArabic) "الصلاة القادمة" else "Next Prayer"
                val prayerName = getDisplayPrayerName(nextPrayerName, nextPrayerNameAr, isArabic)
                val untilText = if (isArabic) "حتى موعد الأذان" else "Until Azan"

                val contentView = buildContentView(isArabic)
                val normalHeader = if (isArabic) "هالة - $nextPrayerText" else "Aura - $nextPrayerText"
                val normalLogo = loadPrayerIcon() // clock-based for normal mode
                contentView.setTextViewText(R.id.notification_header, normalHeader)
                normalLogo?.let { contentView.setImageViewBitmap(R.id.notification_logo, it) }
                contentView.setTextViewText(R.id.notification_title, prayerName)
                contentView.setTextViewText(R.id.notification_time, timeString)
                contentView.setViewVisibility(R.id.notification_until, android.view.View.VISIBLE)
                contentView.setTextViewText(R.id.notification_until, untilText)

                // Same compact card for collapsed and expanded, so the default (expanded) state shows our UI.
                val compactView = buildCollapsedView(isArabic, normalHeader, normalLogo, prayerName, timeString, contentView)
                var bigView = bigViewFor(compactView, contentView)
                if (azkarMode != null || checkMode != null || jumuahMode != null || summaryMode != null) {
                    // One layout holding the Next Prayer row and the item rows (an <include>, no nested RemoteViews).
                    val stack = RemoteViews(packageName, AzkarCard.stackLayoutId(isDarkTheme(), isArabic))
                    stack.setTextViewText(R.id.notification_header, nextPrayerText)
                    normalLogo?.let { stack.setImageViewBitmap(R.id.notification_logo, it) }
                    stack.setTextViewText(R.id.notification_title, prayerName)
                    stack.setTextViewText(R.id.notification_time, timeString)
                    val gone = android.view.View.GONE
                    val shown = android.view.View.VISIBLE
                    if (azkarMode != null) AzkarCard.fillRow(this, stack, azkarMode)
                    stack.setViewVisibility(R.id.azkar_root, if (azkarMode != null) shown else gone)
                    stack.setViewVisibility(R.id.stack_div_azkar, if (azkarMode != null) shown else gone)
                    if (checkMode != null) PostCheckCard.fillRow(this, stack, checkMode)
                    stack.setViewVisibility(R.id.post_check_root, if (checkMode != null) shown else gone)
                    stack.setViewVisibility(R.id.stack_div_pc, if (checkMode != null) shown else gone)
                    if (jumuahMode != null) JumuahCard.fillRow(this, stack, jumuahMode)
                    stack.setViewVisibility(R.id.jumuah_root, if (jumuahMode != null) shown else gone)
                    stack.setViewVisibility(R.id.stack_div_jm, if (jumuahMode != null) shown else gone)
                    if (summaryMode != null) DailySummaryCard.fillRow(this, stack, summaryMode)
                    stack.setViewVisibility(R.id.daily_summary_root, if (summaryMode != null) shown else gone)
                    stack.setViewVisibility(R.id.stack_div_ds, if (summaryMode != null) shown else gone)
                    bigView = stack
                }
                // Just arrived: for 30 s the collapsed card shows the newest item itself, then Next Prayer returns on top.
                val azkarFeaturedMs = if (azkarMode != null) AzkarCard.featuredRemainingMs(azkarMode) else 0L
                val checkFeaturedMs = if (checkMode != null) PostCheckCard.featuredRemainingMs(checkMode) else 0L
                val jumuahFeaturedMs = if (jumuahMode != null) JumuahCard.featuredRemainingMs(jumuahMode) else 0L
                val summaryFeaturedMs = if (summaryMode != null) DailySummaryCard.featuredRemainingMs(summaryMode) else 0L
                val featuredMs = maxOf(azkarFeaturedMs, checkFeaturedMs, jumuahFeaturedMs, summaryFeaturedMs)
                featuredRunnable?.let { featuredHandler.removeCallbacks(it) }
                featuredRunnable = null
                if (featuredMs > 0) {
                    featuredRunnable = Runnable { refreshNotification() }.also { featuredHandler.postDelayed(it, featuredMs + 200) }
                }
                val collapsedView = when {
                    featuredMs <= 0 -> compactView
                    summaryMode != null && summaryFeaturedMs >= maxOf(azkarFeaturedMs, checkFeaturedMs, jumuahFeaturedMs) ->
                        DailySummaryCard.collapsedRow(this, summaryMode)
                    jumuahMode != null && jumuahFeaturedMs >= maxOf(azkarFeaturedMs, checkFeaturedMs) -> JumuahCard.collapsedRow(this, jumuahMode)
                    checkFeaturedMs >= azkarFeaturedMs && checkMode != null -> PostCheckCard.collapsedRow(this, checkMode)
                    azkarMode != null -> AzkarCard.collapsedRow(this, azkarMode)
                    else -> compactView
                }
                notificationBuilder
                    .setContentTitle("Aura - $nextPrayerText")
                    .setCustomContentView(collapsedView)
                    .setCustomBigContentView(bigView)
                if (azkarMode != null && azkarMode.alertPending) {
                    notificationBuilder
                        .setFullScreenIntent(AzkarCard.openPendingIntent(this, azkarMode.prayerName, azkarMode.prayerNameAr), true)
                        .setOnlyAlertOnce(false)
                        .setPriority(NotificationCompat.PRIORITY_HIGH)
                    AzkarCard.markAlerted(this)
                }
                if (checkMode != null && checkMode.alertPending) {
                    notificationBuilder
                        .setOnlyAlertOnce(false)
                        .setPriority(NotificationCompat.PRIORITY_HIGH)
                    PostCheckCard.markAlerted(this)
                }
                if (jumuahMode != null && jumuahMode.alertPending) {
                    notificationBuilder
                        .setOnlyAlertOnce(false)
                        .setPriority(NotificationCompat.PRIORITY_HIGH)
                    JumuahCard.markAlerted(this)
                }
                if (summaryMode != null && summaryMode.alertPending) {
                    notificationBuilder.setOnlyAlertOnce(false)
                    DailySummaryCard.markAlerted(this)
                }

                Log.d(TAG, "📱 [NOTIFICATION] Normal mode: $prayerName in $timeString")
            }
        }

        return notificationBuilder.build()
    }

    private fun showAdhanModeNotification(
        builder: NotificationCompat.Builder,
        isArabic: Boolean,
        now: Long,
        prayerName: String,
        prayerNameAr: String,
        iqamaTime: Long,
        adhanEndTime: Long
    ) {
        val isIqamaArrived = iqamaTime > 0 && now >= iqamaTime

        val contentView = buildContentView(isArabic)

        // Header
        val headerText = if (isArabic) "هالة 🔔 وقت الصلاة" else "Aura 🔔 Prayer Time"
        contentView.setTextViewText(R.id.notification_header, headerText)

        // Prayer icon — always mosque icon during adhan mode (iqama countdown + after)
        val adhanLogo = loadMosqueIcon()
        adhanLogo?.let { contentView.setImageViewBitmap(R.id.notification_logo, it) }

        // Prayer name — show Jumu'ah on Fridays for Zuhr
        val displayName = getDisplayPrayerName(prayerName, prayerNameAr, isArabic)
        contentView.setTextViewText(R.id.notification_title, displayName)

        // Time field: iqama countdown OR mosque icon at iqama time
        val timeText = if (isIqamaArrived) {
            "🕌"
        } else if (iqamaTime > 0) {
            val remaining = iqamaTime - now
            val mins = (remaining / 60000).toInt()
            val secs = ((remaining % 60000) / 1000).toInt()
            if (isArabic) {
                val minsAr = toEasternArabic(mins.toLong())
                val secsAr = toEasternArabic(secs.toLong())
                "الإقامة بعد ${minsAr}د ${secsAr}ث"
            } else {
                "Iqama in ${mins}m ${secs}s"
            }
        } else {
            if (isArabic) "🕌 حان وقت الصلاة" else "🕌 Time to pray"
        }
        contentView.setTextViewText(R.id.notification_time, timeText)

        // Until label
        val untilText = if (isIqamaArrived) {
            if (isArabic) "حان وقت الصلاة" else "Time to pray"
        } else {
            ""
        }
        if (untilText.isNotEmpty()) {
            contentView.setViewVisibility(R.id.notification_until, android.view.View.VISIBLE)
            contentView.setTextViewText(R.id.notification_until, untilText)
        } else {
            contentView.setViewVisibility(R.id.notification_until, android.view.View.GONE)
        }

        val compact = buildCollapsedView(isArabic, headerText, adhanLogo, displayName, timeText, contentView)
        builder
            .setContentTitle(headerText)
            .setCustomContentView(compact)
            .setCustomBigContentView(bigViewFor(compact, contentView))

        Log.d(TAG, "📱 [ADHAN_MODE] $prayerName | iqamaArrived=$isIqamaArrived | time=$timeText")
    }

    private fun showReminderModeNotification(
        builder: NotificationCompat.Builder,
        isArabic: Boolean,
        now: Long,
        prayerName: String,
        prayerNameAr: String,
        prayerTime: Long
    ) {
        val contentView = buildContentView(isArabic)

        // Header
        val headerText = if (isArabic) "هالة - تذكير الصلاة" else "Aura - Prayer Reminder"
        contentView.setTextViewText(R.id.notification_header, headerText)

        // Mosque icon for reminder mode
        val reminderLogo = loadMosqueIcon()
        reminderLogo?.let { contentView.setImageViewBitmap(R.id.notification_logo, it) }

        val displayName = getDisplayPrayerName(prayerName, prayerNameAr, isArabic)
        val reminderPrefs = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        if (reminderPrefs.getString("reminder_kind", null) == "pre") {
            // Pre-prayer reminder: information only, fixed N (no countdown, no question)
            val preTitle = ReminderLogic.title(isArabic)
            val preBody = ReminderLogic.body(displayName, displayName, reminderPrefs.getInt("reminder_minutes", 10), isArabic)
            contentView.setTextViewText(R.id.notification_title, preTitle)
            contentView.setTextViewText(R.id.notification_time, preBody)
            contentView.setViewVisibility(R.id.notification_until, android.view.View.GONE)
            val compact = buildCollapsedView(isArabic, headerText, reminderLogo, preTitle, preBody, contentView)
            builder
                .setContentTitle(headerText)
                .setCustomContentView(compact)
                .setCustomBigContentView(bigViewFor(compact, contentView))
            Log.d(TAG, "⏰ [REMINDER_MODE] pre-prayer $prayerName (information only)")
            return
        }

        // Title: "Did you pray Zuhr?" (legacy reminder mode)
        val titleText = if (isArabic) "هل صليت $displayName؟" else "Did you pray $displayName?"
        contentView.setTextViewText(R.id.notification_title, titleText)

        // Subtitle: next prayer countdown or time until azan
        val timeRemaining = prayerTime - now
        val minsRemaining = (timeRemaining / 60000).toInt()
        val timeText = if (minsRemaining > 0) {
            if (isArabic) {
                val minsAr = toEasternArabic(minsRemaining.toLong())
                "بعد $minsAr دقيقة أذان"
            } else {
                "$minsRemaining min to azan"
            }
        } else {
            if (isArabic) "حان وقت الأذان" else "Azan time"
        }
        contentView.setTextViewText(R.id.notification_time, timeText)
        contentView.setViewVisibility(R.id.notification_until, android.view.View.GONE)

        val compact = buildCollapsedView(isArabic, headerText, reminderLogo, titleText, timeText, contentView)
        builder
            .setContentTitle(headerText)
            .setCustomContentView(compact)
            .setCustomBigContentView(bigViewFor(compact, contentView))

        Log.d(TAG, "⏰ [REMINDER_MODE] $prayerName |${minsRemaining}min until azan")
    }

    /** Local-timezone day key (year + day-of-year), comparable across years. */
    private fun localDayKey(timeMs: Long): Long {
        val cal = java.util.Calendar.getInstance().apply { timeInMillis = timeMs }
        return cal.get(java.util.Calendar.YEAR) * 1000L + cal.get(java.util.Calendar.DAY_OF_YEAR)
    }

    /**
     * RemoteViews for the notification. While the vibration window runs it is
     * the compact layout with the Stop / Keep Vibration buttons; otherwise the
     * usual layout. Both fill the same text ids, so every mode sets its data the
     * same way and the data stays when the buttons go.
     */
    private fun buildCollapsedView(
        isArabic: Boolean,
        header: CharSequence,
        logo: Bitmap?,
        title: CharSequence,
        time: CharSequence,
        fullView: RemoteViews
    ): RemoteViews {
        if (!useCompactCollapsed(Build.VERSION.SDK_INT)) return fullView
        val view = RemoteViews(packageName, collapsedLayoutId(isDarkTheme(), isArabic))
        // The small card shows only the label ("الصلاة القادمة" / "Next Prayer"), without the app-name prefix.
        val label = header.toString()
            .removePrefix("هالة - ").removePrefix("هالة 🔔 ")
            .removePrefix("Aura - ").removePrefix("Aura 🔔 ")
        view.setTextViewText(R.id.notification_header, label)
        logo?.let { view.setImageViewBitmap(R.id.notification_logo, it) }
        view.setTextViewText(R.id.notification_title, title)
        view.setTextViewText(R.id.notification_time, time)
        return view
    }

    /**
     * Expanded view: the same compact card as the collapsed one, except while the
     * vibration buttons are showing, because only the full layout holds them.
     */
    private fun bigViewFor(compact: RemoteViews, full: RemoteViews): RemoteViews {
        val silentPrefs = getSharedPreferences("aura_silent_mode", Context.MODE_PRIVATE)
        val showButtons = vibrationButtonsVisible(
            silentPrefs.getBoolean("is_silent_active", false),
            silentPrefs.getLong("silent_end_time", 0L),
            System.currentTimeMillis()
        )
        return if (showButtons) full else compact
    }

    private fun buildContentView(isArabic: Boolean): RemoteViews {
        val isDark = isDarkTheme()
        val silentPrefs = getSharedPreferences("aura_silent_mode", Context.MODE_PRIVATE)
        val showButtons = vibrationButtonsVisible(
            silentPrefs.getBoolean("is_silent_active", false),
            silentPrefs.getLong("silent_end_time", 0L),
            System.currentTimeMillis()
        )

        if (!showButtons) {
            val layoutId = when {
                isDark && isArabic -> R.layout.notification_large_dark_rtl
                isDark -> R.layout.notification_large_dark
                isArabic -> R.layout.notification_large_rtl
                else -> R.layout.notification_large
            }
            return RemoteViews(packageName, layoutId)
        }

        val layoutId = when {
            isDark && isArabic -> R.layout.notification_actions_dark_rtl
            isDark -> R.layout.notification_actions_dark
            isArabic -> R.layout.notification_actions_rtl
            else -> R.layout.notification_actions
        }
        val view = RemoteViews(packageName, layoutId)
        view.setTextViewText(R.id.btn_stop_vibration, if (isArabic) "إيقاف الاهتزاز" else "Stop Vibration")
        view.setTextViewText(R.id.btn_keep_vibration, if (isArabic) "إبقاء الاهتزاز" else "Keep Vibration")
        view.setOnClickPendingIntent(
            R.id.btn_stop_vibration,
            vibrationActionIntent("com.aura.hala.DISMISS_SILENT", REQ_STOP_VIBRATION)
        )
        view.setOnClickPendingIntent(
            R.id.btn_keep_vibration,
            vibrationActionIntent("com.aura.hala.EXTEND_SILENT", REQ_KEEP_VIBRATION)
        )
        Log.d(TAG, "🔕 [VIBRATE_BUTTONS] Shown in the foreground notification")
        return view
    }

    /** Broadcast to ToggleSilentModeReceiver, so a tap needs no screen unlock for the app itself. */
    private fun vibrationActionIntent(action: String, requestCode: Int): PendingIntent {
        val timesPrefs = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
        val intent = Intent(this, ToggleSilentModeReceiver::class.java).apply {
            this.action = action
            timesPrefs.getString("adhan_prayer_name", null)?.let {
                putExtra(PrayerAlarmReceiver.EXTRA_PRAYER_NAME, it)
            }
            timesPrefs.getString("adhan_prayer_name_ar", null)?.let {
                putExtra(PrayerAlarmReceiver.EXTRA_PRAYER_NAME_AR, it)
            }
        }
        return PendingIntent.getBroadcast(
            this, requestCode, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    private fun isDarkTheme(): Boolean = ThemedNotification.isDark(this)

    // Mosque icon — shown during adhan mode
    private fun loadMosqueIcon(): Bitmap? = loadIcon(R.drawable.ic_mosque)

    // Prayer-specific icon — matches the actual prayer name
    private fun loadPrayerIconForPrayer(prayerName: String): Bitmap? {
        val resId = when (prayerName) {
            "Fajr"    -> R.drawable.ic_prayer_fajr
            "Sunrise" -> R.drawable.ic_prayer_fajr
            "Zuhr", "Dhuhr" -> R.drawable.ic_prayer_dhuhr
            "Asr"     -> R.drawable.ic_prayer_afternoon
            "Maghrib" -> R.drawable.ic_prayer_maghrib
            "Isha"    -> R.drawable.ic_prayer_isha
            else      -> R.drawable.ic_mosque
        }
        return loadIcon(resId)
    }

    private fun loadPrayerIcon(): Bitmap? {
        // Icon based on phone clock time, not prayer times
        val calendar = java.util.Calendar.getInstance()
        val hour = calendar.get(java.util.Calendar.HOUR_OF_DAY)

        val resId = when (hour) {
            in 0..4 -> R.drawable.ic_prayer_isha
            in 5..6 -> R.drawable.ic_prayer_fajr
            in 7..11 -> R.drawable.ic_prayer_dhuhr
            in 12..15 -> R.drawable.ic_prayer_dhuhr
            in 16..17 -> R.drawable.ic_prayer_afternoon
            in 18..19 -> R.drawable.ic_prayer_maghrib
            else -> R.drawable.ic_prayer_isha
        }
        return loadIcon(resId)
    }

    private fun loadIcon(resId: Int): Bitmap? {
        return try {
            val drawable = ResourcesCompat.getDrawable(resources, resId, null)
            if (drawable != null) {
                val bitmap = Bitmap.createBitmap(128, 128, Bitmap.Config.ARGB_8888)
                val canvas = android.graphics.Canvas(bitmap)
                drawable.setBounds(0, 0, 128, 128)
                drawable.draw(canvas)
                bitmap
            } else null
        } catch (e: Exception) {
            Log.e(TAG, "Error loading icon $resId: ${e.message}")
            null
        }
    }

    private fun calculateTimeRemaining(): Pair<Long, String> {
        // Return 0 if prayer data not loaded
        if (nextPrayerTime == null) {
            return Pair(0, "--")
        }

        val now = System.currentTimeMillis()
        val prayerTime = nextPrayerTime!!

        var remaining = prayerTime - now

        // If prayer time has passed
        if (remaining < 0) {
            remaining = 0
        }

        val hours = remaining / 3600000
        val minutes = (remaining % 3600000) / 60000

        // Labeled units: "1س 45د" (Arabic) or "1h 45m" (English)
        val timeString = if (currentLanguage == "ar") {
            if (hours > 0) {
                "${toEasternArabic(hours)}س ${toEasternArabic(minutes)}د"
            } else {
                "${toEasternArabic(minutes)}د"
            }
        } else {
            if (hours > 0) {
                "${hours}h ${minutes}m"
            } else {
                "${minutes}m"
            }
        }

        return Pair(remaining, timeString)
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        Log.d(TAG, "🔄 [TASK_REMOVED] App removed from recents — scheduling service restart")
        scheduleRestartIfNeeded(5_000L)
    }

    override fun onDestroy() {
        instance = null
        updateRunnable?.let { handler?.removeCallbacks(it) }
        super.onDestroy()
        scheduleRestartIfNeeded(2_000L)
    }

    private fun shouldAutoRestart(): Boolean {
        if (!SessionState.isSessionActive(this, "fg_restart")) return false
        val settingEnabled = FlutterPrefs.getBoolean(this, "background_notification_enabled", true)
        val userStopped = getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
            .getBoolean(KEY_USER_STOPPED, false)
        return isAutoStartAllowed(settingEnabled, userStopped)
    }

    /**
     * Restart the service via AlarmManager after [delayMs].
     *
     * Never call startForegroundService() directly here: on Android 12+ starting
     * a foreground service from the background (which onDestroy/onTaskRemoved are)
     * throws ForegroundServiceStartNotAllowedException. An exact alarm gets the
     * brief FGS-start exemption, so this is the safe path. Skipped entirely when
     * the user deliberately stopped the service.
     */
    private fun scheduleRestartIfNeeded(delayMs: Long) {
        if (!shouldAutoRestart()) {
            Log.d(TAG, "🛑 [RESTART] User stopped the service — not restarting")
            return
        }
        val restartIntent = Intent(applicationContext, PrayerForegroundService::class.java)
        val pendingIntent = PendingIntent.getService(
            applicationContext, REQ_RESTART, restartIntent,
            PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE
        )
        val alarmManager = getSystemService(ALARM_SERVICE) as android.app.AlarmManager
        val triggerAt = System.currentTimeMillis() + delayMs
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setExactAndAllowWhileIdle(
                    android.app.AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent
                )
            } else {
                alarmManager.setExact(android.app.AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
            }
            Log.d(TAG, "🔄 [RESTART] Scheduled service restart in ${delayMs}ms")
        } catch (e: Exception) {
            Log.e(TAG, "❌ [RESTART] Failed to schedule restart: ${e.message}")
        }
    }

    // Method to update prayer times from within the service
    fun updateFromFlutter(prayerTimesMap: Map<String, String>, nextPrayer: String, nextPrayerAr: String, nextTime: Long, language: String) {
        // Update language
        currentLanguage = language

        // Update next prayer info
        nextPrayerName = nextPrayer
        nextPrayerNameAr = nextPrayerAr
        nextPrayerTime = nextTime
        isPrayerDataLoaded = true

        // Update all prayer times
        val prayerKeys = listOf("fajr_time", "sunrise_time", "dhuhr_time", "asr_time", "maghrib_time", "isha_time")
        for (key in prayerKeys) {
            val value = prayerTimesMap[key]
            if (value != null) {
                val time = value.toLongOrNull()
                if (time != null) {
                    prayerTimes[key] = time
                }
            }
        }

        Log.d(TAG, "✅ [UPDATE] Updated from Flutter: next prayer = $nextPrayer at $nextTime")

        // Force update notification immediately
        updateNotification()
    }

    /**
     * Request Flutter to recalculate prayer times by launching MainActivity briefly.
     * This ensures fresh prayer times are saved to SharedPreferences when the app
     * hasn't been opened for a new day.
     */
    private fun getDisplayPrayerName(name: String?, nameAr: String?, isArabic: Boolean): String {
        val isFriday = java.util.Calendar.getInstance().get(java.util.Calendar.DAY_OF_WEEK) == java.util.Calendar.FRIDAY
        val isZuhr = name == "Zuhr" || name == "Dhuhr"
        return when {
            isFriday && isZuhr -> if (isArabic) "الجمعة" else "Jumu'ah"
            isArabic -> nameAr ?: name ?: ""
            else -> name ?: ""
        }
    }

    private fun requestFlutterUpdate() {
        Log.d(TAG, "🔄 [REFRESH] Recalculating prayer times natively...")
        val ok = NativePrayerCalculator.calculateAndSave(this)
        if (ok) {
            // Reload the freshly written times into the service's own cache
            loadPrayerTimes()
        } else {
            Log.w(TAG, "⚠️ [REFRESH] Native recalc skipped — will refresh on next app open")
        }
    }

    // Convert Western Arabic numerals to Eastern Arabic numerals
    private fun toEasternArabic(number: Long): String {
        val western = "0123456789"
        val eastern = "٠١٢٣٤٥٦٧٨٩"
        return number.toString().map { digit ->
            val index = western.indexOf(digit)
            if (index >= 0) eastern[index] else digit
        }.joinToString("")
    }
}
