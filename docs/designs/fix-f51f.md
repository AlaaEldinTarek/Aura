# Fix F51f — Focus Mode takes the screen back from the adhan

- **Status:** Draft, not approved. Option A, azkar scope and "skip the S28 rerun" chosen by the owner 2026-11-30; all decisions closed, in review
- **Date:** 2026-11-30
- **Level:** C for the code (needs this spec approved and the phrase "approve phase f51f"); this document is level A
- **Branch:** `fix/f51f` (to be created from `main`)
- **Finding:** F51f (MEDIUM): adhan beats Focus Mode. Device check S28 (partial, 2026-11-29)
- **Line references:** based on `main` 9dbabc3
- **Terminology:** F## = finding, S## = device check (`.project-docs/reference/device-checklist.md`)

--------------------------------------------------------------------------------

## Problem

While a Focus Mode session runs, `FocusModeService` checks every 100 ms whether `FocusModeActivity` is visible
and relaunches it if not (`FocusModeService.kt:104-119`, `relaunchActivity()` at `:338`). A full-screen
`TYPE_APPLICATION_OVERLAY` touch blocker also swallows all touches (`:100-102`, `addTouchBlocker()`).

When the adhan fires, `AdhanFullScreenActivity` (native azan UI, must keep launching at azan time per `CLAUDE.md`)
comes to the front. The monitor sees the focus screen is no longer visible and brings it back at once, so the
adhan screen is covered and its controls (✕, Stop Vibrate, Keep Vibrate) cannot be reached through the blocker.

**Evidence (S28, nova 5T, 2026-11-29, 1.1.0+60; `dumpsys usagestats`, 1 s resolution, VERIFIED):**

| Time | Event |
| --- | --- |
| 17:00:09 | `FocusModeActivity` resumed (alarm fired, session started, 15 min) |
| 17:03:00 | `AdhanFullScreenActivity` resumed and paused; `FocusModeActivity` resumed again in the same second |
| 17:03:01 | `AdhanFullScreenActivity` stopped |
| 17:09:00 | `AzkarFullScreenActivity` displaced the same way (focus screen resumed within the same second) |

**Not established (UNVERIFIED):** whether the adhan audio played (`AdhanPlayer` uses a plain `MediaPlayer`, so
media stream rules apply, but Focus Mode also sets DND priority or silent ringer, `FocusModeService.kt:408-433`), whether
the ✕ was tappable, and how a user can stop the adhan during a session. The S28 run had no capture for 17:00-17:05
(logcat died at 16:53, the scheduled check ran at 17:10); see `log/2026-11-30.md`.

**User impact:** a user in a Focus session at prayer time sees no adhan screen (at most about 1 s) and may not be
able to stop the adhan audio, while the product rule is that the adhan UI always appears at azan time.

--------------------------------------------------------------------------------

## Goals

1. At azan time the adhan screen stays in front and its controls work during a Focus session.
2. The Focus timer keeps its wall-clock accuracy (it already derives from `focusStartedAt`, so a pause does not
   shift the end time).
3. After the adhan screen closes, the session resumes without user action (Option A) or is ended cleanly (Option B).

## Non-goals

- No change to when or how the adhan fires (`PrayerAlarmReceiver.kt` is not touched).
- No launch of `MainActivity` from native code (`CLAUDE.md` rule).
- No change to notification IDs, channels, prefs keys, MethodChannels or Firestore paths.
- No change to the volume-up exit (F52f, S44).

--------------------------------------------------------------------------------

## Options

### A — Pause the relaunch monitor while the adhan screen is visible (recommended)

- `AdhanFullScreenActivity` gets a companion `isActivityVisible` flag, set in `onResume` and cleared in `onPause`
  / `onDestroy` (same pattern as `FocusModeActivity.isActivityVisible`, `FocusModeActivity.kt:50`).
- `FocusModeService.monitorRunnable` skips both the relaunch and the touch-blocker re-add while
  `AdhanFullScreenActivity.isActivityVisible` is true.
- The touch blocker is made pass-through (`FLAG_NOT_TOUCHABLE`) or removed while the adhan screen is visible, and
  restored when it closes, so ✕, Stop Vibrate and Keep Vibrate work.
- When the adhan screen closes the existing 100 ms monitor brings the focus screen back; the timer continues from
  `focusStartedAt`.
- Azkar: `AzkarFullScreenActivity` gets the same flag and the monitor skips while either screen is visible
  (decided 2026-11-30; S28 showed it displaced the same way at 17:09:00).

Risks: lock-task mode (`startLockTask()`) may constrain what can stay in front (the adhan screen did resume in S28,
so same-package activities are allowed, UNVERIFIED for a longer stay); a missed `onPause` leaves the monitor paused,
so the flag must also be cleared in `onDestroy` and guarded by a maximum pause (suggest the adhan screen's own
timeout) so Focus Mode cannot stay unlocked forever.

### B — End the Focus session at azan time

`PrayerAlarmReceiver` (or the adhan screen) asks `FocusModeService` to stop and restore sound; the task is not
completed. Simpler, but loses the rest of the session and touches `PrayerAlarmReceiver.kt` (an "edit carefully" file).

### C — Leave as is

Rejected: it contradicts the rule that the adhan UI always appears at azan.

--------------------------------------------------------------------------------

## Open decisions (owner)

1. ~~Option A (pause) or Option B (end the session) at azan time?~~ **Decided 2026-11-30: Option A (pause).**
   Option B is no longer in scope; `PrayerAlarmReceiver.kt` stays untouched.
2. ~~Should the azkar screen get the same treatment as the adhan screen?~~ **Decided 2026-11-30: yes.**
3. ~~Rerun S28 before code to learn whether the adhan audio plays during Focus Mode?~~ **Decided 2026-11-30: skip.**
   The PR is limited to the screen and touch fix. Whether the adhan audio plays under Focus Mode stays UNVERIFIED;
   if the S28 rerun after the fix shows it does not, record it as a new finding.

--------------------------------------------------------------------------------

## Files (Option A, estimate)

- `android/app/src/main/kotlin/com/aura/hala/AdhanFullScreenActivity.kt` (visibility flag)
- `android/app/src/main/kotlin/com/aura/hala/FocusModeService.kt` (monitor skip, touch-blocker toggle)
- `android/app/src/main/kotlin/com/aura/hala/AzkarFullScreenActivity.kt` (visibility flag, same pattern)
- Tests: new `android/app/src/test/kotlin/com/aura/hala/FocusAdhanOverlapTest.kt`
- Docs: `.project-docs/modules/focus-mode.md`, `.project-docs/modules/notifications-native.md`

## Contract check

| Contract | Verdict |
| --- | --- |
| Notification IDs 5996, 5998, 9999 and adhan IDs | Unchanged |
| `AdhanFullScreenActivity` launches at azan | Unchanged (it must keep doing so) |
| Prefs keys, MethodChannels, intent extras | None added or changed |
| `PrayerAlarmReceiver.kt`, `DailySummaryReceiver.kt` | Not touched |

## Tests (source-text style, as in `AzkarLaunchTest`)

- T1: `AdhanFullScreenActivity` and `AzkarFullScreenActivity` each declare a companion `isActivityVisible` set in
  `onResume` and cleared in `onPause` and `onDestroy`.
- T2: `FocusModeService.monitorRunnable` checks both flags before calling `relaunchActivity()` and
  `addTouchBlocker()`.
- T3: the touch blocker is not touchable (or removed) while either screen is visible and restored afterwards.
- T4: a maximum pause exists so a stuck flag cannot disable the monitor indefinitely.

## Device check

| Step | Description |
| --- | --- |
| S28 (rerun) | Focus task due about 3 min before the next adhan, 15 min. At azan: adhan screen stays in front, audio plays, ✕ and Stop Vibrate work, focus screen returns after it closes, timer end time unchanged. Record the screen and keep logcat running from before the adhan |
| S28b | Same with a long adhan left open: focus screen does not steal the screen back before the adhan screen finishes. Also check the azkar screen at iqama stays in front the same way |
| S44 | Regression: three quick volume-up presses still exit Focus Mode |
