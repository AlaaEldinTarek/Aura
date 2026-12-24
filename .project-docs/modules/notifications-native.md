# Notifications & native Android
Verified against code 2026-11-07 (reference/2026-11-07_DRIFT_REPORT.md). IDs/channels: contracts/notification-ids.md.
Folder view: `android/app/src/main/kotlin/com/aura/hala/README.md`. Invariant (never launch MainActivity from native
code): CLAUDE.md Rules.

## Three-layer notification system
1. **Flutter `NotificationService`** schedules; on Android most deliveries go native (`scheduleNativeNotification` on
   `com.aura.hala/prayer_alarms` → `NativeNotificationReceiver`, EMUI workaround): pre-prayer reminder
   (`notification_reminder_minutes`, default 10), "Remind Me Again" (5 min before), daily task summary (3999, repeats),
   wird reminders. Task reminders → native `scheduleNativeTaskReminder` → `TaskReminderReceiver` (`task_reminder_minutes`,
   default 30; no time → 9 AM; snooze 30 min). Still plugin-based on Android: daily task digest 4001 (8:00, one-shot,
   re-armed by prayer side effects; duplicates 3999, F52e) and achievement notifications (achievements.md).
2. **Native `PrayerAlarmReceiver`**: exact AlarmManager at prayer time → adhan audio + **minimal** notification (channel
   `prayer_times`, no actions, `setTimeoutAfter(3000)`) with `setFullScreenIntent`, and also a direct
   `startActivity(AdhanFullScreenActivity)`.
3. **Post-prayer + daily summary**: prayer-tracking.md § Native status sync.

## Native files (`android/app/src/main/kotlin/com/aura/hala/`, 30 `.kt`)
- `MainActivity.kt` — FlutterActivity; registers 8 MethodChannels (contracts/method-channels.md); notification channels.
- `PrayerAlarmReceiver.kt` — prayer alarm → adhan + notification + vibrate window (`RINGER_MODE_VIBRATE`, duration from
  FlutterPrefs `silent_mode_duration`, default 20) + post-prayer check (30 min) + azkar alarm. Do NOT modify its
  notification IDs. After Fajr/Isha → `PrayerForegroundService.requestFlutterUpdateStatic` → `NativePrayerCalculator`.
- `DailySummaryReceiver.kt` — configurable daily time; reads `prayer_status_{name}_{date}` from `aura_prayer_times`,
  shows summary, reschedules, prunes keys > 7 days; creates channel `prayer_tracking` if absent. Don't change key format.
- `DailyRecalcReceiver.kt` — exact alarm 00:05: native recalculation, reschedules itself. `PrayerRecalcWorker.kt` —
  WorkManager backup recalculation (scheduled from `MainActivity` and `PrayerBootReceiver`).
- `NativePrayerCalculator.kt` — reads lat/lng + method + madhab from `aura_prayer_times`; prefers the 7 days Flutter
  caches (`cached_{date}_*`, today … +6), else calculates with `calculate(lat, lng, y, m, d, zone, method, madhab)`;
  saves results, reschedules alarms. The calculation is a line-by-line port of adhan 2.0.0+1 in `adhan/` (18 files
  mirroring the package's `lib/src`, MIT `LICENSE` in that folder; do not edit except to re-port), equal to the Dart
  package (plus Umm al-Qura Dhuhr +3) within ±1 min — `NativePrayerCalculatorParityTest` (JVM, golden fixture
  `test/fixtures/prayer_parity.csv`). Logs `⚠️ No cached times for {date} — using native fallback` and
  `⚠️ Unknown method '…' — using MWL` (tag `NativePrayerCalc`).
- Adhan alarms from Dart (FX-0): each of the five prayers (1001, 1003–1006) is scheduled at its next occurrence (today
  if ahead, else tomorrow from cached day +1), replacing the old alarm with the same `PendingIntent`; no cancel call.
  Post-prayer checks (request code + 2000) are never cancelled: a check whose new time + 30 min is already past keeps
  its old alarm. A prayer moved later after it fired is guarded only by the 6-hour duplicate guard.
- `AdhanPlayer.kt` — singleton MediaPlayer, per-prayer audio + reciter via `AdhanFiles.resolve` (reads `selected_adhan_id`
  from `FlutterPrefs`), vibration. `previewAdhan(context, id)` plays without storing. Only `play()` is `@Synchronized`
  (`stop` / `releasePlayer` / `isPlaying` are not; F51 backlog). Plays on the alarm stream (`USAGE_ALARM`, F78), the preview too. `AdhanFiles.kt` — validates reciter id `[a-z0-9_]+`.
- `AdhanFullScreenActivity.kt` — over lock screen. Pulse during adhan; then iqama countdown (polls
  A34-5: on Android 15+ (`SDK_INT >= 35`, forced edge-to-edge) `applySystemBarInsets` adds the system-bar insets to the X button's top margin and the button row's bottom margin (`adhanInsetsToApply`); below 35 nothing changes.
  `AdhanPlayer.isPlaying()` every 500 ms, reads `adhan_iqama_time`). Exits: ✕, Back, auto-finish at iqama (or 3 s when
  none) → launches `AzkarFullScreenActivity`; volume keys stop audio, and that press changes no volume (F78). "Stop Vibrate"/"Keep Vibrate" only when the
  vibrate window is active and `FlutterPrefs.getBoolean("silent_mode_enabled")` (F49a fixed); "Keep Vibrate" is a no-op, "Stop
  Vibrate" does not close the screen.
- `AzkarAlarmReceiver.kt` (iqama + 10 min, or adhan + 15 min; IDs 9001–9006) → `AzkarFullScreenActivity.kt`
  (post-prayer azkar counters; extra items at Fajr/Maghrib). Double launch: F51j.
- `JumuahReminderReceiver.kt` — see Jumu'ah below.
- `PrayerBootReceiver.kt` — after boot/update: at once (`goAsync` + a thread, behind the session gate) `PrayerRescheduler` (prayer alarms
  from the saved times, no foreground service), daily summary, `rescheduleJumuahReminder()`, daily recalc, F59 replay; after 30 s the same
  re-arm again plus the recalc worker and the foreground service via `startServiceIfAllowed` (F51i fixed; F51l). The 30 s timer alone could
  be frozen by the Android 14 cached-app freezer, and a dataSync service cannot be started from a boot receiver on Android 15+ (spec
  `docs/designs/fix-boot-rearm-frozen-process.md`, option B).
- `PrayerRescheduler.kt` — `rescheduleFromSavedTimes(context)`: arms the five prayer alarms from `aura_prayer_times`, native recalc when none is in the future. Shared by the boot receiver and `PrayerRescheduleService`. F58 (EMUI sends no boot broadcast): `rearmIfMissingAsync(context, goAsync(), caller)` is called from the `onUpdate` of `AllPrayersWidget`, `DailyContentWidget`, `TasksWidget` and `NextTaskWidget`; behind the session gate, it re-arms from the saved times only when a prayer with a future saved time has no registered alarm (`FLAG_NO_CREATE` lookup; a reboot clears every alarm). Helps only users with an Aura widget on the home screen (spec `docs/designs/fix-emui-boot-rearm.md`, option A).
- `ToggleSilentModeReceiver.kt` (also contains `SilentOffReceiver`) — vibrate-window actions.
  Restore (end of window and "Stop Vibrate", both via `restoreRingerMode`): puts `saved_ringer_mode` back only while the
  phone is still in vibrate (`SilentModeState.shouldRestoreRingerMode`, F51s). Under Focus Mode's Do Not Disturb the
  saved value can be a stale silent (0), so a phone that is no longer in vibrate is left alone. It is also left alone while a Focus session is
  still running (`SilentModeState.isFocusSessionActive` over the `aura_focus_state` prefs, F56); Focus restores its own mode. Boot restore
  (`PrayerBootReceiver`) keeps its own restore, unchanged. F76: while Do Not Disturb is on (`SilentModeState.isDndOn`), the adhan
  starts no vibrate window and "Keep Vibrate" does not write the ringer mode, because that write makes Android turn DND off
  (spec `docs/designs/fix-dnd-dropped-at-adhan.md`, option A). (The unused `SilentModeAutomation.cancelAll` and `StopAdhanReceiver`
  were removed, F51q.)
- `NativeNotificationReceiver.kt`, `TaskReminderReceiver.kt` — native delivery for Flutter-scheduled notifications
  (layer 1); set `widget_target_tab`.
  F59: `schedule()` also saves a record per notification id (prefs `aura_native_notif_records`); `PrayerBootReceiver` replays them after boot behind the session gate (`replayAll`; repeating records roll forward by whole days, past one-shots are dropped, `NativeNotifReplay`). `cancel()` and the logout cleanup remove the records.
- `FlutterPrefs.kt` — read/write `FlutterSharedPreferences` with `flutter.` prefix (`putInt` stores Long).
- Deleted (F51q / F52o), no sender, caller or manifest entry: `SilentModeAutomation.kt`, `StopAdhanReceiver.kt`, `BackgroundServiceHandler.kt`,
  `RingProgressView.kt`, `AuraAccessibilityService.kt`, `WidgetUpdateService.kt`.
- Widgets: widgets.md · Focus Mode: focus-mode.md

## Jumu'ah reminder
- Fridays 30 min before Zuhr (fallback 11:30 if `dhuhr_time` missing); gate FlutterPrefs `jumua_reminder_enabled`;
  channel `jumuah_reminder` (HIGH), ID 8001; bilingual; weekly reschedule. Uses the last stored `dhuhr_time`, not
  Friday's (F51p).
- Flutter control: `scheduleJumuahReminder` / `cancelJumuahReminder` on `com.aura.hala/prayer_alarms`.

## Foreground service notification (`PrayerForegroundService`)
- START_STICKY; 60 s tick. Channel `prayer_foreground_channel_v4`, IMPORTANCE_HIGH, VISIBILITY_PUBLIC, PRIORITY_MAX,
  CATEGORY_ALARM; deleted and recreated only when its importance is below HIGH (F51p).
- 4 layouts: `notification_large` (LTR), `notification_large_rtl`, `notification_large_dark`, `notification_large_dark_rtl`.
- Collapsed view (A34-1): 4 compact layouts `notification_collapsed`, `_rtl`, `_dark`, `_dark_rtl` (title + time only, about 57 dp), picked by `PrayerForegroundService.collapsedLayoutId` and passed to `setCustomContentView`; the `large` / `actions` layouts stay the `setCustomBigContentView` view. A collapsed custom view gets about 64 dp, the large layouts are about 100 dp (they were cut off on the Galaxy A34).
  RTL: `notification_until` before `notification_time` in XML; time uses `textDirection="ltr"`.
- Normal mode: "1h 45m" / "45m" ("Xس Yد" in Arabic, Eastern numerals). Adhan mode: "Iqama in Xm Ys" + 2 action buttons.
- Normal-mode icon by **phone clock hour** (NOT prayer times): 0–4 Isha, 5–6 Fajr, 7–15 Dhuhr, 16–17 Asr, 18–19 Maghrib,
  20–23 Isha. Adhan and reminder modes use `ic_mosque`.
- Stale or missing times: `requestFlutterUpdate()` calls `NativePrayerCalculator.calculateAndSave()` then
  `loadPrayerTimes()` — does NOT launch MainActivity. The only `MainActivity` reference is the notification's tap
  `PendingIntent` (user-initiated). Control channel `com.aura.hala/background_service` (handled in `MainActivity`).

## Gotchas
- Notification channel importance: Android won't downgrade; call `deleteNotificationChannel()` before recreating.
  Cannot delete while a foreground service is active — wrap in try-catch `SecurityException`.
- `AndroidManifest.xml`: 23 `<uses-permission>` (all unique; the duplicate INTERNET line was removed, F52o), 20 receivers,
  3 services, 4 activities.
- Old backup layouts were removed (116547e). Never put backup layouts inside `res/` (it can break the resource merger).
  The four tracked files with shell-command names under `res/` were deleted (F52o); their content stays in git history.
