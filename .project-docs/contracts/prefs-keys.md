# Contract — SharedPreferences files & keys
Verified 2026-11-06 at 4aa1022 by static grep (Step 2). Source for every row: grep of `lib/` + `android/app/src/main/kotlin/`.
Confidence: `Verified` = both sides found and read; `Partial` = one side only or dynamic; `Unknown` = not found.

## The rule
Flutter `shared_preferences` ≠ native Kotlin file. The plugin's real file is **`FlutterSharedPreferences`** with every key
prefixed **`flutter.`** — `${packageName}_preferences` is NOT it (reads return defaults; writes are invisible to Dart).
In Kotlin, use `FlutterPrefs.kt` for any setting Flutter saved (handles file name, key prefix, Long-stored ints).
The plugin caches in memory on the Dart side — after native writes call `prefs.reload()` before reading (see `_handleWidgetIntent`).
VERIFIED: the only Kotlin access to `FlutterSharedPreferences` is through `FlutterPrefs.kt` (no raw `"flutter."` literals).

History: this mismatch caused Arabic text missing in full-screen azan, silent mode not working, azan/post-check/
daily-summary notifications always English, daily summary time reverting to 21:00, and the Jumu'ah toggle ignored after reboot.

## Files (Kotlin `getSharedPreferences` call counts)
| File | Sites | Used by | Confidence |
| --- | --- | --- | --- |
| `aura_prayer_times` | 43 | PrayerForegroundService, PrayerAlarmReceiver, AdhanFullScreenActivity, DailySummaryReceiver, NativePrayerCalculator, JumuahReminderReceiver, PrayerWidgets, DailyContentWidget, MainActivity (channel writes) | Verified |
| `aura_silent_mode` | native state only | AdhanFullScreenActivity, ToggleSilentModeReceiver, PrayerForegroundService, MainActivity (clears the flags on start when a timed window ended more than 5 min ago; end time 0 = permanent vibrate is never cleared; `SilentModeState`) | Verified (native state: `is_silent_active`, `saved_ringer_mode`, `silent_end_time`; `silent_mode_enabled` moved to `FlutterSharedPreferences` — F49a fix) |
| `aura_prefs` | 0 | none | Verified. All readers removed by settings-bridge: `adhan_enabled` W/R (now `FlutterSharedPreferences`); `language` reader (F49h); `customAdhanPath` (F49b: resolved from `selected_adhan_id`); `notifications_enabled` dead check (F49i, commit 4). File is vestigial — no writer, no reader |
| `aura_tasks_widget` | 3 (`TasksWidget.kt:19,261`, `MainActivity.kt:323`) | TasksWidget, MainActivity `updateTasksWidget` | Partial — undocumented before Step 2 |
| `aura_focus_state` | 2 (`FocusModeService.kt:33`) | FocusModeService writes it (`task_id`, `duration_minutes`, `started_at`, `saved_ringer_mode`, `saved_dnd_filter`, …) and READS `saved_ringer_mode` / `saved_dnd_filter` in `enableSilentMode` on a restart (F51m, F51s; pinned by `test/core/services/f51m_source_test.dart` T5, T6) | Verified (the earlier "write-only" note was wrong) |
| `aura_focus_mode` | 0 | RESERVED, never written on devices: only the removed `ACTION_FOCUS_COMPLETE` branch wrote it (`completed_task_id`, `completed_at`; F51q) | Removed |
| `FlutterSharedPreferences` (`flutter.`) | via `FlutterPrefs.kt` | Flutter plugin + Kotlin | Verified |
| `${packageName}_preferences` | 3 (`FocusModeActivity.kt`, `FocusModeService.kt` `ACTION_TASK_DONE` branch (no sender, kept: F51t pins it), `MainActivity.kt`) | Focus Mode ONLY: native writes, MainActivity reads for `getFocusCompletedTaskId` — do NOT use for anything else | Verified |

## Cross-boundary keys — `FlutterSharedPreferences` (Dart name; stored as `flutter.<name>`)
| Name | Dart location | Kotlin location | Read/Write | Dynamic? | Confidence |
| --- | --- | --- | --- | --- | --- |
| `silent_mode_enabled` | `shared_preferences_service.dart:201–202`, `prayer_screen.dart:1422` | `PrayerAlarmReceiver.kt`, `AdhanFullScreenActivity.kt` (via `FlutterPrefs`) | Dart W / Kotlin R | No | Verified (F49a fix) |
| `adhan_enabled` | `adhan_player_service.dart` (`setEnabled`) | `AdhanPlayer.play`, `AdhanPlayer.previewAdhan` (via `FlutterPrefs`) | Dart W / Kotlin R | No | Verified (settings-bridge: one copy, `aura_prefs` duplicate removed) |
| `selected_adhan_id` | `adhan_downloads_screen.dart` (select / reset / delete) | `AdhanPlayer.play` via `AdhanFiles.resolve` (via `FlutterPrefs`) | Dart W / Kotlin R | No | Verified (settings-bridge). Android reciter rule: folder `PathUtils.getDataDirectory(context)/adhans`, file `adhan_<id>.mp3`, id `[a-z0-9_]+`; anything else → built-in adhan (prayer) or nothing (preview). Android only; Windows uses `adhans/<prayerName>.mp3` |
| `background_notification_enabled` | `shared_preferences_service.dart` | `PrayerForegroundService.kt` (`startServiceIfAllowed`, `shouldAutoRestart`, `onStartCommand` null-intent), `PrayerBootReceiver.kt` (via `startServiceIfAllowed`), `DailyRecalcReceiver.kt` (via `startServiceIfAllowed`) (all via `FlutterPrefs`) | Dart W / Kotlin R | No | Verified (F51i fix). Note: `foreground_service_enabled` is a Dart-only running-state flag, not the persistent setting |
| `prayer_tracking_notifications_enabled` | `shared_preferences_service.dart` | `DailySummaryReceiver.kt:90`, `PrayerAlarmReceiver.kt:580`, `PrayerBootReceiver.kt:97` | Dart W / Kotlin R | No | Verified |
| `daily_summary_time` | `shared_preferences_service.dart` | `DailySummaryReceiver.kt:151`, `PrayerBootReceiver.kt:99` | Dart W / Kotlin R | No | Verified |
| `jumua_reminder_enabled` | `preferences_provider.dart`, `notification_service.dart` | `JumuahReminderReceiver.kt:24,105` | Dart W / Kotlin R | No | Verified |
| `silent_mode_duration` | `shared_preferences_service.dart`, `app_constants.dart` | `PrayerAlarmReceiver.kt:722`, `ToggleSilentModeReceiver.kt:102` (getInt, Long-safe) | Dart W / Kotlin R | No | Verified |
| `theme_mode` (`AppConstants.keyThemeMode`) | `app_constants.dart:56` | `PrayerForegroundService.kt:662` | Dart W / Kotlin R | No | Verified |
| `widget_navigate_to_tab` | `main_wrapper_screen.dart` | `MainActivity.kt:57` (putInt) | Kotlin W / Dart R | No | Verified (resolves D7) |
| `pending_complete_task_id` | `main_wrapper_screen.dart` (`_handleWidgetIntent`, resume and start; now completes only, never un-completes, one id or several comma separated) | `TasksWidget.kt:52,290` (one id), `TaskReminderReceiver.kt` Done button (appends an id; T2b) | Kotlin W / Dart R | No | Verified (code) |
| `task_snoozed_until_<taskId>` | `notification_service.dart` (`scheduleTaskReminder` guard, `cancelTaskNotification` removes it) | `TaskReminderReceiver.kt` Remind Later writes it (Long, ms; Done removes it; T2b) | Dart W+R, Kotlin W | No | Verified (code) |
| `widget_open_task_form` | `main_wrapper_screen.dart` | `TasksWidget.kt:63` | Kotlin W / Dart R | No | Verified |

## Cross-boundary keys — `aura_prayer_times` (Dart writes via channel args → MainActivity)
| Name | Dart location | Kotlin location | Read/Write | Dynamic? | Confidence |
| --- | --- | --- | --- | --- | --- |
| `fajr_time`, `sunrise_time`, `dhuhr_time`, `asr_time`, `maghrib_time`, `isha_time` (Dart builds every key with `nativePrayerKey`, `prayer_time_rules.dart`; an orphan `zuhr_time` may exist on old installs, no reader) | channel `updatePrayerTimes` | W `NativePrayerCalculator.kt:73–78` + MainActivity; R receivers/widgets, `JumuahReminderReceiver.kt:32` | both W, Kotlin R | No | Verified |
| `next_prayer_name`, `next_prayer_name_ar`, `next_prayer_time` | channel `updatePrayerWidgets` | W `MainActivity.kt:293–295`, `NativePrayerCalculator.kt:82`; R ×8 | both W, Kotlin R | No | Verified (cached scalar — see memory "next-prayer architecture") |
| `language`, `location_name`, `themeMode` | `prayer_widget_service.dart` args | W `MainActivity.kt:285–287`; R: 14 × `aura_prayer_times`, 2 × `aura_tasks_widget` (`language`; search `getString("language"` on c5a848e, after F49h), `DailyContentWidget.kt:80` (`themeMode`) | Dart→Kotlin | No | Verified. `language` is a known channel-pushed duplicate of `flutter.language` (F67) |
| `{prayer}_iqama_time` (fajr/dhuhr/asr/maghrib/isha) | built with `nativePrayerKey` + `_iqama_time` | W `MainActivity.kt:297–299` (map passthrough); R `PrayerAlarmReceiver.kt:545–549` | Dart→Kotlin | Yes | Verified |
| `cached_{yyyy-MM-dd}_{name}` | `prayer_times_provider.dart` → `buildNativeCache` (`prayer_refresh.dart`) → `BackgroundServiceManager.cacheAccuratePrayerTimes` (`background_service_manager.dart:121–127`) | W `MainActivity.kt:698–704` (drops old `cached_*`); R `NativePrayerCalculator.kt:177–190` (`readCached`) | Dart→Kotlin | Yes | Verified. Days today … +6 (FX-0; 42 keys); `{name}` = fajr, sunrise, dhuhr, asr, maghrib, isha |
| `prayer_latitude`, `prayer_longitude`, `prayer_calc_method`, `prayer_asr_madhab` | channel args | 3 sites each | Dart→Kotlin | No | Partial (Dart arg site per key not mapped) |
| `prayer_calc_method` values | `CalculationMethod.name` (`prayer_settings.dart`), mapped from the stored `calculation_method` by `calculationMethodFromPref` | `NativePrayerCalculator.kt` method table | Dart→Kotlin | No | Contract strings (FX-0): `muslimWorldLeague`, `isna`, `egyptian`, `makkah`, `karachi`, `tehran`, `kuwait`, `fixedAngle`, `proportional`, `qatar`, `dubai`, `turkey`, `singapore`, `moonsightingCommittee`. Change Dart, Kotlin and this file in one commit |
| `prayer_asr_madhab` values | `AsrMadhab.name`, mapped from the stored `asr_madhab` ('Shafi' / 'Hanafi', any case) by `asrMadhabFromPref` | `NativePrayerCalculator.kt` (`"hanafi"` → shadow 2, else Shafi) | Dart→Kotlin | No | Contract strings: `shafi`, `hanafi` |
| `prayer_status_{name}_{YYYY-MM-DD}` | R only via `getNativePrayerStatuses` → parsed `prayer_alarm_service.dart:317–321`; cleared via `clearNativePrayerStatus` | W `PrayerAlarmReceiver.kt:389`, `NativeNotificationReceiver.kt:120`; R `PrayerAlarmReceiver.kt:419`, `DailySummaryReceiver.kt:100,168` (prune), `MainActivity.kt:543` (skips value `synced`) | Kotlin W / Dart R | Yes | Verified. Dart sync: `PrayerAlarmService.syncNativePrayerStatuses(userId)` (`prayer_alarm_service.dart:309`), called by `_syncThenLoadPrayerStatus()` (`main_wrapper_screen.dart:125,249`), which replaced `_syncNativePrayerStatuses()` in 088d2cb |

## Native-only keys (Kotlin ↔ Kotlin; listed so refactors don't drop them)
- `aura_prayer_times`: `adhan_active`, `adhan_end_time`, `adhan_iqama_time` (abs ms, 0 = none), `adhan_prayer_name(_ar)`,
  `reminder_active`, `reminder_prayer_name(_ar)`, `reminder_prayer_time`, `reminder_kind` (`pre` = pre-prayer reminder),
  `reminder_minutes` (lead time the alarm was armed with), `reminder_target_{Prayer}` (next prayer time recorded when a
  reminder is armed, so `rearmReminderAlarms` works without today's times; Fajr, Zuhr, Asr, Maghrib, Isha),
  `combined_widget_tab_{widgetId}`,
  `last_adhan_fired_{name}` (6 h duplicate guard, `PrayerAlarmReceiver`), `fg_user_stopped` (`PrayerForegroundService`;
  cleared by `startService`, so boot ignores it — findings F51i).
- `aura_focus_state` (`FocusModeService`): read AND written (see the table row); it is NOT write-only. `aura_focus_mode` is reserved and never written since the dead `ACTION_FOCUS_COMPLETE` path went (F51q).
- `aura_silent_mode`: `is_silent_active`, `saved_ringer_mode`, `silent_end_time` (native state only; `silent_mode_enabled`
  now read from `FlutterSharedPreferences` via `FlutterPrefs` — F49a fix).
- `aura_tasks_widget`: `task_count`, `tasks_done`, `tasks_total`, `streak`, `language`, `task_{i}_{id|title|time|category|priority|overdue|subtaskDone|subtaskTotal}`, `saved_date` (local `yyyy-MM-dd`, English digits; written natively by `MainActivity` `updateTasksWidget` via `tasksWidgetToday()`, no Dart change; `TasksWidget` and `NextTaskWidget` treat a snapshot whose `saved_date` is not today as empty: `task_count`, `tasks_done`, `tasks_total` read as 0, `streak` unchanged; a snapshot without `saved_date` counts as current; F51o P3).
- `aura_prefs`: vestigial file, all readers removed by settings-bridge commits 2–4. Previously held
  `notifications_enabled` (F49i), `adhan_enabled`, `language` (F49h), `customAdhanPath` (F49b).
- `${packageName}_preferences`: `focus_completed_task_id`, `focus_task_was_completed`.

## Dart-only keys (FlutterSharedPreferences; no Kotlin reader found)
- Tasks: `task_notifications_enabled`, `task_reminder_minutes` (also desktop; Kotlin reads it through `FlutterPrefs.getInt` for the task reminder Remind Later delay, `TaskReminderReceiver.kt`, default 30; Dart still the only writer), `task_sort_order`, `task_category_filter`,
  `task_streak_count`, `task_streak_date`.
- Wird: `wird_settings` (JSON), `wird_streak_count`, `wird_streak_date`,
  `wird_total_days_completed`, `wird_progress_history` (JSON, pruned to 90 days), `wird_completed_juz` (JSON list),
  `wird_khatm_count`, `wird_khatm_dates` (JSON list),
  `wird_local_updated_at_ms` (int, epoch ms; set by `_pushToCloud` for logged-in users; read by `syncFromFirestore` to guard against overwriting offline changes — F52g) — all in `wird_service.dart`.
  `wird_total_pages_read` is no longer written or read (P4b of wird-marker): `creditPages`, `removePages`, `resetAllProgress`,
  `getFullState` and the `wird/data` sync skip it, and `achievement_service.dart` reads the marker instead. The legacy
  `recordPagesRead`, the last writer, was deleted in P5 together with `_totalPagesKey`. Old values stay in prefs unused
  and are not deleted by the app; the cloud `totalPagesRead` field is likewise ignored, not deleted.
- Wird marker: `wird_marker` (JSON, the marker record; mirrors `users/{uid}/wird/marker`) and `wird_marker_undo` (JSON,
  one-step undo record, local only, never synced) — both in `wird_marker_service.dart`.
- Auth / guest: `is_guest` (`AppConstants.keyIsGuest`; via `SharedPreferencesService.isGuest` / `setGuest`; written by
  `login_screen.dart` and `auth_provider.dart`, read by Splash routing and `_syncUserData`), `guest_sync_prompt_uid`
  (String uid; written on every actual sign-in by `GuestTaskSync.noteSignIn`; removed when the one sync prompt is
  evaluated), `pending_guest_migration_uid` (legacy, no longer written; read once to owe one prompt, then removed —
  never treated as consent).
- Guest tasks: `guest_tasks` (JSON list; `guest_task_store.dart` is the only reader/writer). Entries without `syncOwner`
  are unassigned guest tasks. Entries an account accepted also hold `syncOwner`, `syncRevision`, `syncAttempted`,
  `syncDeleted`, and are removed after the server confirms them.
- Start-up: `first_launch` (bool, default true; `AppConstants.keyFirstLaunch`; via `SharedPreferencesService.isFirstLaunch`
  / `setFirstLaunch`; set false by onboarding `_finish`; read by Splash routing (`resolveSplashRoute`) and by Login /
  Signup / "Continue as guest" (`resolvePostAuthRoute`): false = returning user on this device → Home). Doc row added
  2026-11-09 (spec fix-signin-onboarding); key unchanged.
- Azkar: `azkar_state` (JSON `AzkarState`, `dateKey` = today), `azkar_streak_date` (`yyyy-MM-dd`) — `azkar_provider.dart`.
- Dhikr: `custom_dhikr_presets` (JSON list of `DhikrPreset`) — `dhikr_screen.dart` `_customPresetsKey`.
- Quran: `quran_bookmarks` (JSON list), `quran_reading_progress` (JSON) — `quran_bookmark_service.dart`.
- `focus_a11y_ever_enabled`: **removed** in bc765f6 ("Remove accessibility service") with `AuraAccessibilityService`
  (manifest comment `AndroidManifest.xml:340`); no replacement key. Old installs may still hold it — orphan, harmless.
- Tutorial-seen flags (`app_constants.dart` `keyTutorial*`, via `SharedPreferencesService`): `tutorial_completed`,
  `tutorial_prayer_seen`, `tutorial_quran_seen`, `tutorial_tasks_seen`, `tutorial_juz_seen`, `tutorial_bookmarks_seen`,
  `tutorial_wird_seen`, `tutorial_reader_seen`.

Added 2026-11-18 (S05 reminder, `docs/designs/fix-prayer-reminder.md`): Flutter prefs `notification_reminder_minutes` (5/10/15/30, default 10; any other value reads as 10) is now read natively through `FlutterPrefs` in `PrayerAlarmReceiver.scheduleReminderAlarm`, and `prayer_notifications_enabled` (the Prayer-screen "Reminder Prayer" switch, the only on/off) is read natively too.

T6 (post-prayer azkar card): no new prefs read natively. `AzkarCard` reads only what the other themed cards already read: `language` in `aura_prayer_times` (`ThemedNotification.isArabic`) and the Flutter pref `theme_mode` through `FlutterPrefs` (`ThemedNotification.isDark`). The azkar streak (`azkar_state`, `azkar_streak_date`) is not read: it counts the Morning/Evening azkar sessions, not this post-prayer screen.

T7 (Jumu'ah card): no new prefs. `JumuahCard` reads `language` and `dhuhr_time` in `aura_prayer_times` (the receiver passes `dhuhr_time` as today's Zuhr; unknown or past = text only, no countdown) and the Flutter pref `theme_mode` through `FlutterPrefs`. Notification id 8001 and channel `jumuah_reminder` are unchanged; the tap PendingIntent uses the new activity request code 8003.
