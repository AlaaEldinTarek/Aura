# Contract — notification IDs & channels
Verified 2026-11-06 at 4aa1022 by static grep (Step 2). Do NOT modify IDs. All IDs share one Android NotificationManager
(same package, null tag), so Dart `flutter_local_notifications` and Kotlin `NotificationManagerCompat` IDs collide if equal.

## Notification IDs
| ID / range | Purpose | Dart location | Kotlin location | Dynamic? | Confidence |
| --- | --- | --- | --- | --- | --- |
| 1–6 | Flutter prayer notifications (`_fajrNotificationId`…) | `notification_service.dart:74–79` | — | No | Partial (Dart only) |
| 1001–1006 | Adhan notification (Fajr, Sunrise, Dhuhr/Zuhr, Asr, Maghrib, Isha) | — | `PrayerAlarmReceiver.kt:48–53, getNotificationId :73` | No | Partial (Kotlin only) |
| 2001–2006 | Reminder IDs / request codes: after-adhan snooze (`scheduleDelayedReminder`); the notification-ID constants are unused (no separate reminder notification exists; the reminder is a mode of 9999). Dead path, finding F69 | — | `PrayerAlarmReceiver.kt:56–61, :85, :889–895` | No | Partial (Kotlin only) |
| 2101–2106 | Pre-prayer reminder **request codes only** (`requestCode + 1100`, `PrayerAlarmReceiver`); posts no notification of its own (spec `docs/designs/fix-prayer-reminder.md`, owner-confirmed 2026-11-18) | — | `PrayerAlarmReceiver.kt` (`scheduleReminderAlarm`, `ReminderLogic.requestCode`) | No | Code on branch `fix/prayer-reminder`, not device-verified |
| 2000 | PrayerRescheduleService foreground notification | — | `PrayerRescheduleService.kt:30` | No | Partial (Kotlin only) |
| 3999 | Task daily summary | `notification_service.dart:805` | (`cancelNativeNotification` passthrough) | No | Verified |
| 4001 | **Retired** (F20c+F52e): was daily task digest (08:00), consolidated into 3999. No new alarm arms this ID. Upgrade cleanup in `NotificationService.initialize()`. F8 collision risk eliminated. | ~~`notification_service.dart:1021`~~ | — | No | Retired |
| 4000–4999 | Task reminders, `4000 + hash % 1000` | `notification_service.dart:669` | via `scheduleNativeTaskReminder` | Yes (hash) | Verified |
| 5001–5006 | Flutter-side prayer notifications (`_getNotificationId + 5000`) | `notification_service.dart:431` | — | No | Partial |
| +5000 offset | "Remind again" re-schedule of a native notification. No live producer today (F4 spec 1.4: only the dead `scheduleDailyPrayers` path passes a prayer name) | — | `NativeNotificationReceiver.kt:131` | Yes | Partial |
| 5100–5119 | Wird reminders (max 10 used) | `notification_service.dart:1105–1159` | via `scheduleNativeNotification` | Yes | Verified |
| 5996 | Focus Mode relaunch full-screen notification (cancelled on stop) | — | `FocusModeService` `relaunchActivity` | No | Partial (added 2026-11-07, F51f) |
| 5998 | Focus Mode foreground service | — | `FocusModeService.kt:32` | No | Partial |
| 5999 | RESERVED, unused since F51q: was the never-posted Focus Mode end notification; the dead path was removed. Do not reuse the number (the Dart test reserves 5996-5999) | — | — | No | Partial |
| 6001–6006 | Post-prayer "Did you pray?" checks | `notification_service.dart:1285,1341,1371` (`6000 + id`; scheduler at :1265 has no caller found — F12) | `PrayerAlarmReceiver.kt:65–70, :97`; channel `post_prayer_check` (was `prayer_tracking`); card = ONGOING custom view in the style of the foreground vibration card (P2b: PRIORITY_MAX, PUBLIC, 4 layouts `notification_post_check_card*.xml` by app theme and language, 4 buttons Done / Late / Missed / Remind Later, same view collapsed and expanded, `setTimeoutAfter` 30 min), no system action buttons; PendingIntent request codes Done/Late/Missed/Remind Later = id+1..+4, body tap id+5; table in `PostCheckActions.kt` (F72) | No | Verified (both sides) |
| 7001 | Daily prayer summary (native card, owner `DailySummaryCard`, channel `prayer_tracking`) | `_jumuahNotificationId = 7001` (legacy Jumu'ah alarm id). Dart no longer cancels it directly (F7): `scheduleJumuahReminder` / `cancelJumuahReminder` call `_cancelLegacyJumuahAlarm`, which cancels only if `pendingNotificationRequests()` lists 7001 (`lib/core/utils/legacy_jumuah.dart`); guard test `test/core/utils/no_direct_cancel_7001_test.dart` | `DailySummaryReceiver.kt:20`, `DailySummaryCard.kt` (`NOTIFICATION_ID`) | No | Verified (code, P1 tests); device check P2 pending — spec `docs/designs/fix-f7-jumuah-7001.md` |
| 20000–20999 | Achievement unlocked, `20000 + FNV-1a(achievement id) % 1000` (F4; was `7100 + hash % 1000`). Shown, never scheduled; Android system card only while the app is not in the foreground | `notification_service.dart` `showAchievementNotification`, `lib/core/utils/achievement_notification_id.dart` | — | Yes (hash) | Verified (code, tests); device check P2 pending — spec `docs/designs/fix-f4-achievement-ids.md` |
| 7100–8099 | Unused since F4 (reserved, do not reuse; the old achievement block that overlapped 8001) | — | — | — | — |
| 8001 | Jumu'ah reminder (no longer overlapped by achievements, F4) | — | `JumuahReminderReceiver.kt:19` / `JumuahCard.NOTIFICATION_ID` | No | Partial (Kotlin only) |
| 9000–9006 | Post-prayer azkar (Fajr 9001 … Isha 9006; Dhuhr/Zuhr 9003) | — | `AzkarAlarmReceiver.getAzkarNotificationId` | No | Partial (added 2026-11-07) |
| 9999 | Prayer foreground service | — | `PrayerForegroundService.kt:32` | No | Partial |

PendingIntent request-code offsets (not notification IDs, but must stay unique): `PrayerAlarmReceiver` +1000/+2000
(`:147,:348,:372,:810`; planned +1100 for the pre-prayer reminder, 2101–2106), `FocusModeReceiver` base 5000 range 5000–14999 (`REQUEST_CODE_SLOTS = 10_000`, F51m), `TasksWidget` widgetId +1000/+2000/+5000.
Added 2026-11-07 (Kotlin EGM): silent restore 3999 (`SilentOffReceiver`), azkar 3000–3006, daily summary 7001,
Jumu'ah 8001, daily recalc 9100, test adhan 9999, `NativeNotificationReceiver` / `TaskReminderReceiver` id, id+1, id+2 (+3),
Focus relaunch 5996. Foreground-service silent buttons 8001/8002 removed (dead code, F68).
Added 2026-11-11 (F68) and removed 2026-11-14: silent-mode control notification 8100, channel `silent_mode_control` and PendingIntent request
codes 8100/8101. The Stop / Keep Vibration buttons now live in the foreground-service notification 9999
(`PrayerForegroundService`, request codes 9101 Stop and 9102 Keep, broadcasts to `ToggleSilentModeReceiver`); `MainActivity` deletes the old
channel at launch. Spec: `docs/designs/fix-silent-mode-buttons-in-fgs.md`. Full per-file list: `android/app/src/main/kotlin/com/aura/hala/README.md`.

## Channels
| Channel ID | Dart location | Kotlin location | Confidence |
| --- | --- | --- | --- |
| `prayer_foreground_channel_v4` | — | `PrayerForegroundService.kt:30` (old docs said `prayer_foreground_channel`) | Partial |
| `prayer_times` | `notification_service.dart:45` | `MainActivity.kt:116`, `PrayerAlarmReceiver.kt:798` | Verified |
| `prayer_tracking` | — | `MainActivity.kt:157`, `DailySummaryReceiver.kt:81`, `PrayerAlarmReceiver.kt:913` | Partial |
| `post_prayer_check` | — (Dart does not reference it) | `PostCheckActions.CHANNEL_ID`, created by `PostCheckCard.ensureChannel` (called from `PrayerAlarmReceiver.showPostPrayerCheckNotification` and `MainActivity`); IMPORTANCE_HIGH; used by the 6001–6006 post-check card only (`docs/designs/fix-post-check-custom-card.md` P1) | Verified (code) |
| `prayer_check` | `notification_service.dart:70` | — | Partial |
| `task_reminders` | `notification_service.dart:50` | `TaskReminderReceiver.kt:37` | Verified |
| `jumuah_reminder` | `notification_service.dart:55` | `JumuahReminderReceiver.kt:20` | Verified |
| `wird_reminder` | `notification_service.dart:60` | via `NativeNotificationReceiver` extra `channel_id` | Partial |
| `achievement_unlocked` | `notification_service.dart:65` | — | Partial |
| `azkar_reminder` | — | `AzkarAlarmReceiver.kt:29` | Partial |
| `focus_mode` | — | RESERVED, never created: `FocusModeReceiver.createNotificationChannel` was never called and was removed (F51q). Do not reuse the id | Partial |
| `focus_mode_service` | — | `FocusModeService.kt:31` | Partial |
| `prayer_reschedule` | — | `PrayerRescheduleService.kt:31` | Partial |
| `channel_id` | — | `NativeNotificationReceiver.kt:44` is the **extra key**, not a channel; channel comes from Dart | — |

Added 2026-11-18 (S05 reminder spec): 4001–4006 was checked for the reminder and is NOT free (4001 = retired, see row; 4000–4999 = task reminders), so the reminder uses 2101–2106. No 21xx value is used anywhere in `android/app/src/main`, `lib` or `test`. Full request-code table: `docs/designs/fix-prayer-reminder.md`.
