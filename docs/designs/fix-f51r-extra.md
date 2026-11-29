# Fix spec: F51r extra exact-alarm sites

Status: Done — P1 merged in PR #170 (merge a32e183); the failure path was not run (see `.project-docs/STATE.md`). Phase P1 approved by the owner 2026-11-29 ("approve phase P1 for F51r extra sites"); this overrides Decision 1 of `docs/designs/fix-f51r.md` (which chose the seven named sites only).

Branch: `fix/f51r-extra` (from main ad2b6bf). Tag: fix track P2 (platform guard), low risk. Follows `docs/designs/fix-f51r.md` (PR #157), which left these five sites out.

Claims below were checked in source on 2026-11-29. No device check was run.

## Finding

`AlarmManager.setExact*` can throw `SecurityException` on Android 12-12L when "Alarms & reminders" is revoked. The seven named sites were guarded in PR #157. Five more calls have the same defect (VERIFIED: no `try` around the call in any of them):

| File | Function | Caller context |
| --- | --- | --- |
| `AzkarAlarmReceiver.kt` | `schedule(context, prayerName, prayerNameAr, triggerTimeMs)` | post-prayer azkar alarm |
| `DailySummaryReceiver.kt` | `schedule(context, timeStr)` | daily summary alarm (a file CLAUDE.md marks "edit carefully") |
| `FocusModeReceiver.kt` | `scheduleFocusAlarm(...)` | Focus Mode task alarm |
| `ToggleSilentModeReceiver.kt` | `scheduleSilentOff(context, silentEndTime)` | silent-mode end alarm |
| `MainActivity.kt` | `testAdhanNow` channel handler | dev test adhan in 10 seconds |

## Fix (P1, Kotlin only)

Same pattern as PR #157: put the exact-alarm block in `try { ... } catch (e: SecurityException) { Log.e(TAG, "❌ ..."); return }`, with the `return` before the "scheduled" log, so a revoked permission neither crashes the process nor logs a false success.

- The four receivers: `Log.e` with the file TAG, then `return`.
- `MainActivity` `testAdhanNow`: the handler must answer the channel exactly once, so the "scheduled" log and `result.success(true)` sit inside the `try`, and the catch logs and answers `result.error("EXACT_ALARM_DENIED", e.message, null)`. The Dart caller (`PrayerAlarmService.testAdhanNow`) already wraps the call in try/catch and the dev tile checks `canScheduleExactAlarms` first, so no Dart change.

Unchanged: the success path, alarm times, request codes, notification IDs and channels, log tags, and the prefs keys. Ignoring whitespace the diff is additions only.

## Tests

`test/contracts/f51r_extra_source_test.dart` (T1-T6): each of the four receiver functions has a `try` before the exact call, a `catch (e: SecurityException)` after the legacy `setExact` branch, and a `return` before the "scheduled" log; `testAdhanNow` answers once (success inside the `try`, error in the catch); each of the four files still has exactly one exact-alarm call. Verified to fail against the old Kotlin.

## Risks

- A swallowed failure means that alarm silently does not arm, no worse than the crash it replaces. Settings still shows the permission state (`canScheduleExactAlarms`). A user-visible warning is out of scope (new UI).
- `ToggleSilentModeReceiver`: silent mode is switched on and the silent-end time is stored before `scheduleSilentOff` runs, so if the end alarm is refused the phone stays silent until the user toggles it. Before this change the process crashed at the same point and left the same state; this fix does not worsen it and does not repair it. UNVERIFIED on a device. A real repair (restore on failure) is a separate item.
- `DailySummaryReceiver.schedule` is also reached from boot or reschedule paths: a swallowed failure there leaves no summary alarm until the next reschedule. UNVERIFIED which callers re-arm it.

## Verification

- `flutter analyze` and `flutter test`: pass/fail only. `./gradlew :app:compileDebugKotlin` and `:app:testDebugUnitTest` (the known `AlarmCleanupTest.table_isExactlyTheInventory` failure also fails on clean main).
- Not run: the failure path (needs an API 31-32 emulator or phone with "Alarms & reminders" off; the test phone is API 29), and a device check that the azkar, daily summary, Focus Mode and silent-off alarms still fire.
