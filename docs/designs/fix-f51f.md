# Fix F51f — Focus Mode takes the screen back from the adhan

- **Status:** Approved for code (phase f51f, owner 2026-11-30). Option A, azkar scope and "skip the S28 rerun" chosen by the owner 2026-11-30; all decisions closed; code-accuracy review applied 2026-11-30 (see "Review log")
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
- A second Focus alarm firing during the adhan is out of scope: `FocusModeReceiver` (`FocusModeReceiver.kt:133-144`,
  `CLEAR_TASK`) and the service notification `contentIntent` (`FocusModeService.kt:379-391`) still launch
  `FocusModeActivity` and are not guarded by this fix.

--------------------------------------------------------------------------------

## Options

### A — Pause the relaunch monitor while the adhan screen is visible (recommended)

- `AdhanFullScreenActivity` gets a companion `isActivityVisible` flag (same pattern as
  `FocusModeActivity.isActivityVisible`, `FocusModeActivity.kt:50`). It is set in `onCreate` (and again in
  `onResume`) and cleared in `onPause` and `onDestroy`. Setting it in `onCreate`, not only `onResume`, narrows the
  race at azan start: `FocusModeActivity.onPause` clears its own flag (`:127`) before the adhan screen resumes, and
  a 100 ms monitor tick on the same main thread can land in that gap (a likely cause of the "Focus resumed within
  the same second" symptom in S28; UNVERIFIED).
- Azkar: `AzkarFullScreenActivity` gets the same flag (decided 2026-11-30; S28 showed it displaced the same way at
  17:09:00). It has no `onResume`/`onPause` today, only `onCreate` and `onDestroy`.
- A helper in `FocusModeService`, `isAdhanOrAzkarVisible()`, returns true if either flag is set. The monitor
  relaunches the focus screen only when it has been invisible with both flags false for at least `DEBOUNCE_MS`
  (proposed 500 ms, to confirm in the code phase). This covers the adhan-to-azkar handoff
  (`launchAzkarAndFinish`, `AdhanFullScreenActivity.kt:194-195`), where adhan `onPause` clears its flag before azkar
  `onCreate` runs (both activities are `noHistory`, `AndroidManifest.xml:90, :104`). Trade-off: a real escape from
  the focus screen is relaunched up to `DEBOUNCE_MS` later than today's 100 ms; the S44 regression covers it.
- Touch blocker: `addTouchBlocker()` returns early when `touchBlocker != null` (`FocusModeService.kt:279`), and it is
  called from four places (monitor `:115`, `ACTION_START` `:148`, `ACTION_BLOCK_TOUCH` `:155`,
  `ACTION_RESTART_FOCUS` `:193`). The guard therefore lives inside the service in one place: a state field
  `blockerPassThrough` plus `windowManager.updateViewLayout(...)` toggling `FLAG_NOT_TOUCHABLE` on the existing view
  (re-adding would not change the flags of an existing view). Restore the original flags (`FLAG_NOT_FOCUSABLE`,
  `LAYOUT_IN_SCREEN`, `LAYOUT_NO_LIMITS`, `FULLSCREEN`, `:300-303`) when both flags are false. This makes the
  adhan screen's ✕, Stop Vibrate and Keep Vibrate reachable.
- When the overlay closes the existing monitor brings the focus screen back; the timer continues from
  `focusStartedAt` (`onNewIntent` keeps `startedAtMs`, `FocusModeActivity.kt:269-277`).

Risks:
- Lock-task mode (`startLockTask()`) may constrain what can stay in front (the adhan screen did resume in S28, so
  same-package activities are allowed; UNVERIFIED for a stay of minutes).
- Neither screen has a timeout (VERIFIED in review): the adhan screen stays open through the whole iqama countdown
  (`AdhanFullScreenActivity.kt:63-108`) and the azkar screen ends only on ✕ or when the user leaves. A stuck or very
  long overlay would leave Focus Mode unlocked, so the service enforces `MAX_PAUSE_MS` (proposed 20 min, to confirm in
  the code phase against the longest iqama setting; UNVERIFIED). The service records `pausedSince` with
  `SystemClock.elapsedRealtime()` and, after `MAX_PAUSE_MS`, ignores the flags and relaunches as today. The pause
  state lives in service fields, which are re-initialised on a service restart (`ACTION_START` self-restart,
  `FocusModeService.kt:206-209, :226-228`), so a restart ends the pause by design.
- The Focus timer can expire while paused. `FocusModeActivity.onFinish` -> `performExit` (`:385-419`) still runs in
  the background and stops the service, which should be fine (UNVERIFIED; check in S28b with a short session).
- Adhan `onPause` also fires on screen-off or an incoming call: the flag clears and Focus is relaunched on top.
  Accepted.
- While paused, notification 5996 (full-screen intent re-posted on each relaunch, `FocusModeService.kt:354-369`,
  cancelled only in `stopFocusMode`) is not posted; if one relaunch slips through the race, a stale 5996 may sit
  behind the adhan. The code phase decides whether to `nm.cancel(5996)` when the pause starts.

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

Source-text tests pin exact strings in a bounded window (about 300 characters) or use a small brace-matching helper;
`onResume`/`onPause` do not exist in the overlay activities yet, so the tests assert the new strings.

- T1: `AdhanFullScreenActivity` and `AzkarFullScreenActivity` each declare a companion `isActivityVisible`
  (`private set`), set to true in `onCreate` and `onResume`, and set to false in `onPause` and `onDestroy`.
- T2: `FocusModeService` declares `isAdhanOrAzkarVisible()` reading both flags, and `monitorRunnable` calls it before
  `relaunchActivity()`.
- T3: `FocusModeService` declares `DEBOUNCE_MS` and `MAX_PAUSE_MS` and uses `SystemClock.elapsedRealtime()` for
  `pausedSince`, so a stuck flag cannot disable the monitor indefinitely.
- T4: the pass-through logic is inside `addTouchBlocker()` or a single helper, uses `updateViewLayout` and
  `FLAG_NOT_TOUCHABLE`, and restores the original flags afterwards.

Runtime behaviour cannot be proved by source-text tests; the device checks below carry it.

## Device check

| Step | Description |
| --- | --- |
| S28 (rerun) | Focus task due about 3 min before the next adhan, 15 min. At azan: adhan screen stays in front, audio plays, ✕ and Stop Vibrate work, focus screen returns after it closes, timer end time unchanged. Record the screen and keep logcat running from before the adhan |
| S28b | Same with a long adhan left open: focus screen does not steal the screen back before the adhan screen finishes. Also check the adhan-to-azkar handoff at iqama (azkar stays in front, no flicker of the focus screen) and a short session (1-2 min) that expires while the adhan screen is up |
| S44 | Regression: three quick volume-up presses still exit Focus Mode |

## Review log

- 2026-11-30 code-accuracy review (one reviewer, lightweight, `egm:egm-codebase-details`): FocusModeService line references and the contract claims were accurate. Applied: flag set in `onCreate`, debounce, handoff gap, touch-blocker guard in one place with `updateViewLayout`, `MAX_PAUSE_MS` and `pausedSince`, azkar having no lifecycle overrides, the second-Focus-alarm non-goal, notification 5996 note, test changes. Not run: full EGM review (the fix touches no "edit carefully" file and no native contract).
