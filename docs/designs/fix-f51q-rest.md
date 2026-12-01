# Fix F51q (rest) — dead Kotlin code in live receivers and services

- **Status:** Decisions made 2026-12-01 (all five as recommended). P1 and P2 both approved and implemented 2026-12-01 on `fix/f51q-rest`, PR #191 (not merged); P2 reduced, see the first amendment (the two `FocusModeService` actions stay). Device checks D1, D2, D3 NOT run.
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and one "approve phase" per phase); this document is level A
- **Branch:** `fix/f51q-rest` (to be created from `main`); P1 and P2 are separate sets of commits, approved separately
- **Platform:** Android native Kotlin, manifest, proguard. No Dart change. Windows is not touched.
- **Source:** `reference/findings.md` F51(q), the code items left open by `docs/designs/fix-p6-android-dead.md`
- **Line references:** `origin/main` 9dbabc3, searched 2026-12-01
- **Terminology:** F## = finding, D## = device check. Marks: VERIFIED (searched in code), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## Why this is more careful than the earlier P6 specs

- Kotlin does not warn about unused private functions, so there is no analyzer safety net like Dart's. Every claim below
  rests on a search of `android/`, `lib/` and `test/` plus reading the code, and the Kotlin unit tests and builds.
- Several Kotlin tests read source text (`F51eghklTest`, `ServiceNotificationTextTest`, `AlarmCleanupTest`,
  `SessionStateTest`). The removals below were checked against the strings those tests pin (see Tests).
- Some items are native contracts: a notification ID, a channel id, prefs keys, intent actions. CLAUDE.md says do not
  modify notification IDs without an approved spec, so those are separated into phase P2 and into decision 1.

## One finding is wrong: `aura_focus_state` is NOT write-only (VERIFIED)

F51q, `contracts/prefs-keys.md:65` and `modules/focus-mode.md:30` call the prefs file `aura_focus_state` write-only. It is
read: `FocusModeService.enableSilentMode()` (`FocusModeService.kt:408-414`) reads `saved_ringer_mode` and `saved_dnd_filter`
from it so a restarted Focus Mode restores the right ringer and DND filter (the F51s and F51m work). It stays. The two docs
are corrected in P2 (level A). Nothing in this spec touches that file.

## Evidence (VERIFIED by searching `android/`, `lib/` and `test/` on `origin/main`)

### P1 — adhan, silent mode, dead private functions

| Item | Where | Evidence |
| --- | --- | --- |
| `StopAdhanReceiver` (99 lines) | `StopAdhanReceiver.kt`; manifest `:143-151`; proguard keep `:45` | Nothing sends `com.aura.hala.STOP_ADHAN`: the only references are the manifest filter, the proguard keep, the class itself, and the unused constant `PrayerAlarmReceiver.kt:34` `ACTION_STOP_ADHAN`. The receiver is `exported="false"`, so no other app can send it either |
| `SilentModeAutomation.kt` (91 lines) | object `SilentModeScheduler` (`:26`): `triggerSilentMode` (no-op, logs only), `cancelAll`, `cancelSilentOffAlarm`, private `restoreRingerMode` | `SilentModeScheduler` is referenced nowhere else; its comment (`:91`) says silent mode moved to `ToggleSilentModeReceiver`. Its only log TAG `"SilentMode"` (`:16`) is used nowhere else |
| `ENABLE_SILENT` branch | `ToggleSilentModeReceiver.kt:47-49` and `enableSilentMode` (`:65-113`) | No sender: `AdhanFullScreenActivity.kt:312-313` and `PrayerForegroundService.kt:752, :756` send only `DISMISS_SILENT` and `EXTEND_SILENT`. The manifest filter is `TOGGLE_SILENT` (`:189-196`) and the receiver does not handle that name either (it falls to the `else` log), so only explicit intents reach it |
| helpers that go with `enableSilentMode` | `scheduleSilentOff` (`:261`), `showSilentModeToast` (`:219`) | Each is called only from `enableSilentMode` (read in the class: `dismissSilentMode` and `extendSilentMode` use `vibrate`, `cancelSilentOffAlarm`, `showKeepSilentToast`, `getLanguagePreference`, not these two) |
| `PrayerForegroundService.loadPrayerIconForPrayer` | `PrayerForegroundService.kt:786-797` | Only its definition. The live icon is `loadPrayerIcon()` (phone-clock based, `:799`) |
| `PrayerRescheduleService.calculatePrayerTimes` | `PrayerRescheduleService.kt:151-` (about 17 lines, `@Suppress("unused")`, comment says "kept as dead code reference only") | Only its definition. The service reads real times from prefs |
| `AdhanPlayer.unregisterVolumeReceiver` | `AdhanPlayer.kt:131-` | Body is an empty `try` whose comment says it is handled in `releasePlayer()`; called once at `:47`. `playbackLock` (also in the finding) no longer exists: already removed |

### P2 — Focus Mode (contracts involved)

| Item | Where | Evidence |
| --- | --- | --- |
| `ACTION_FOCUS_COMPLETE` | `FocusModeReceiver.kt:34` and branch `:151-173` | No sender; the manifest filter is only `FOCUS_MODE_ALARM` (`AndroidManifest.xml:257-259`). The branch cancels notification 5999, writes prefs `aura_focus_mode` and broadcasts `com.aura.hala.FOCUS_TASK_DONE`, which nothing receives |
| notification id 5999 and channel `focus_mode` | `FocusModeReceiver.kt:38-39`, `createNotificationChannel` (`:180-196`) | `createNotificationChannel` is never called, so the channel is never created and 5999 is only ever cancelled. `contracts/notification-ids.md:21` already says "never posted (dead path, F51q)" |
| `ACTION_TASK_DONE`, `ACTION_TASK_NOT_DONE` | `FocusModeService.kt:47-48`, branches `:169-184` | No sender (searched the action strings and the constants). The live hand-off to Flutter is written by `FocusModeActivity.kt:479-480` and read and cleared by `MainActivity.kt:920-922`; those stay |

The Dart test `test/core/utils/achievement_notification_id_test.dart` reserves the range 5996-5999; it stays, so no future
notification can reuse 5999.

## Out of scope (and why)

- **`PrayerAlarmReceiver.kt`**: the unreachable Sunrise checks in `onReceive`, the unused constant `ACTION_STOP_ADHAN`
  (`:34`), and the stale comments (`:587-590`). It is an "edit carefully" file (decision 2 keeps the constant).
- **`DailyContentWidget.ACTION_DAILY_UPDATE`** (`:34, :43`): the widget accepts an action nobody sends, but it is part of
  the widget provider's `onReceive` and removing it gains nothing.
- **The `TOGGLE_SILENT` manifest intent filter**: a stale action name; harmless, left as is.
- **Stale comments** elsewhere (StopAdhan KDoc, "20 min", "opens app picker", "updates every second").
- **`aura_focus_state`**: live (see above).

## Plan

### P1 — adhan, silent mode, dead private functions (4 commits)

1. **`StopAdhanReceiver`:** delete the file; remove its `<receiver>` block (manifest `:143-151`) and the proguard keep
   (`proguard-rules.pro:45`). Docs: `kotlin/com/aura/hala/README.md:32`, `modules/notifications-native.md:53`,
   `contracts/intent-extras.md:24` (drop `STOP_ADHAN`), `contracts/prefs-keys.md:18` (drop it from the readers list).
2. **`SilentModeAutomation.kt`:** delete the file. Docs: Kotlin README `:35`, `notifications-native.md:57`,
   `contracts/prefs-keys.md:19` (readers), and the `SilentMode` TAG in `contracts/log-tags.md` (row and TAG list; the
   substring `SilentMode` still matches `ToggleSilentMode` in logcat filters).
3. **`ToggleSilentModeReceiver`:** remove the `ENABLE_SILENT` branch, `enableSilentMode`, `scheduleSilentOff`,
   `showSilentModeToast`, and the imports only they used; fix the class KDoc (`:20`, "Actions: ENABLE_SILENT, …").
   Docs: Kotlin README `:33`.
4. **Dead private functions:** remove `loadPrayerIconForPrayer`, `calculatePrayerTimes` (with its `@Suppress` and comment,
   and anything only it used), and `unregisterVolumeReceiver` with its single call.

### P2 — Focus Mode (2 commits, only if decision 1 is yes)

5. **`FocusModeReceiver`:** remove `ACTION_FOCUS_COMPLETE`, its branch, `FOCUS_NOTIFICATION_CHANNEL`,
   `FOCUS_NOTIFICATION_ID`, `createNotificationChannel`, and the imports only they used. Contracts in the same commit
   (CLAUDE.md): `notification-ids.md:21, :53` (5999 and `focus_mode` marked "reserved, unused since F51q"; the number is
   not reused), `prefs-keys.md:23, :65` (`aura_focus_mode` is no longer written), `modules/focus-mode.md:22, :30`,
   `intent-extras.md` (`FOCUS_TASK_COMPLETE`, `FOCUS_TASK_DONE`).
6. **`FocusModeService`:** remove `ACTION_TASK_DONE`, `ACTION_TASK_NOT_DONE` and their two branches. Keep the
   `${packageName}_preferences` writer in `FocusModeActivity` and the reader in `MainActivity`. Docs: correct the
   "`aura_focus_state` is write-only" claim in `prefs-keys.md:65` and `focus-mode.md:30`.

Docs on the docs branch afterwards (not in the PR): `findings.md` F51q, `work-queue.md`.

Not changed: notification IDs in use, channel ids in use, MethodChannel names, prefs keys in use, `aura_focus_state`,
`${packageName}_preferences`, Dart code, UI, strings, `PrayerAlarmReceiver.kt`, `DailySummaryReceiver.kt`.

## Amendment 2026-12-01 (P2 reduced after #180 merged)

While PR #191 was open, #180 (F51t) merged. It added `TaskReminderCard.cancelForTask` inside `FocusModeService`'s
`ACTION_TASK_DONE` branch and a Kotlin test (`TaskCardCancelTest`) that pins that branch. Merging `main` into #191 therefore
took `main`'s `FocusModeService.kt` unchanged: **commit 6 of this spec (removing `ACTION_TASK_DONE` and
`ACTION_TASK_NOT_DONE`) is dropped; both actions stay.** Nothing sends them (searched again on the merged `main`), so
removing them later is possible but also edits `TaskCardCancelTest`; that is left to the owner. The `FocusModeReceiver`
removal, the contract changes (5999, `focus_mode`, `aura_focus_mode` RESERVED) and the `aura_focus_state` correction are
unchanged. `contracts/prefs-keys.md` keeps the `FocusModeService` writer in the `${packageName}_preferences` row.

## Amendment 2026-12-01 (found while coding P1)

The pre-check below covered only the Kotlin source-text tests. Two **Dart** tests also read Kotlin sources and failed:
`test/contracts/f51r_extra_source_test.dart` T4 (pins the `SecurityException` guard on
`ToggleSilentModeReceiver.scheduleSilentOff`, a function reachable only from the removed `ENABLE_SILENT` branch) and T6
(counts four files with exactly one exact-alarm site; `ToggleSilentModeReceiver.kt` now has none). The owner approved
deleting T4 and dropping that file from T6 in chat; it is the fifth commit of PR #191. For P2, `test/` and
`android/app/src/test` are searched for tests that read `FocusModeReceiver.kt` and `FocusModeService.kt` text before any
code is touched.

## Tests and verification (each phase)

- **T1:** `flutter analyze` (Dart is untouched; 0 errors, count not above 414) and full `flutter test`.
- **T2:** `./gradlew :app:testDebugUnitTest` from `android/` (186 tests on `main`). Source-text tests checked against the
  edits: `F51eghklTest` T4 pins `private fun restoreRingerMode` and its SecurityException text in
  `ToggleSilentModeReceiver.kt` (the top-level function at `:389`, not touched); T7 pins `calculateAndSave` near
  `scheduled == 0` in `PrayerRescheduleService.kt` (not touched); `ServiceNotificationTextTest` pins the ids and channel ids
  `5998`, `focus_mode_service`, `2000`, `prayer_reschedule` (not touched); `AlarmCleanupTest` and `SessionStateTest` pin
  `PrayerForegroundService` text away from the removed function. If any test does fail, it is reported and not edited
  without your go-ahead.
- **T3:** `flutter build apk --debug` and one `flutter build apk --release --obfuscate --split-debug-info=build/debug-info`
  (the proguard edit in P1 commit 1 is only exercised by a release build).
- **T4:** the merged release manifest no longer lists `StopAdhanReceiver` (P1) and still lists every other receiver.

## Device checks (owner, nova 5T) — NOT RUN

- **D1 (P1):** a Test adhan or a real prayer fires; the full-screen adhan and the notification show and sound; the vibrate
  window buttons "Stop vibration" and "Keep vibrate" on the adhan notification still work (they send `DISMISS_SILENT` and
  `EXTEND_SILENT`).
- **D2 (P2):** start a Focus Mode task with a short timer, let it finish, press Done; the card goes and the ringer and DND
  are restored; the three-times Volume Up early exit still works.
- **D3 (P1):** after a reboot (or Force stop and the next wake-up) the prayer alarms are re-armed as before. This covers
  `PrayerRescheduleService`, whose live code is not edited.

## Risk

Medium. The files are small and the removed code has no sender, but this is the adhan, silent-mode and Focus Mode path, and
Kotlin gives no unused-function warning. A hidden caller by string name (`Class.forName`, an intent action typed as a
literal) would not show in a type search, so the action strings were searched as text too (VERIFIED: only the definitions
and manifest filters match). The builds, 186 unit tests and D1 to D3 are the proof. Splitting P1 and P2 keeps the
contract changes (5999, `focus_mode`, `aura_focus_mode`) away from the rest.

## Decisions for the owner (all answered 2026-12-01: accept all five recommendations)

1. **Focus Mode contract items (P2):** remove the dead path and mark 5999, `focus_mode` and `aura_focus_mode` "reserved,
   unused" in the contracts, or leave P2 out and do P1 only? **Answered: do P2 as written.**
2. **`PrayerAlarmReceiver.ACTION_STOP_ADHAN`** (`:34`, unused after P1): leave it (no edit in an "edit carefully" file) or
   remove it too? **Answered: leave it.** It is noted as unused in the docs.
3. **Phases:** approve P1 and P2 separately, one set of commits each, so a failed device check blocks only its phase, or
   approve them together? **Answered: separately.** P1 needs "approve phase f51q-p1", P2 needs "approve phase f51q-p2".
4. **Consequential removals:** may I also remove a private helper or import that a removal leaves unused (for example
   `scheduleSilentOff`, `showSilentModeToast`, imports), checking callers by search? **Answered: yes.** Limit: only what a
   removal leaves unused, proven by search; anything else found stays and is reported.
5. **Verification builds:** may I run the debug build, one release build and the Kotlin unit tests for each phase?
   **Answered: yes.** No install on a phone.
