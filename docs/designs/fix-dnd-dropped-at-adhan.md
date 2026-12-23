# Fix: the adhan turns Do Not Disturb off (F76)

- **Status:** Option A approved by the owner 2026-12-23 ("approve phase f76-p1"); implemented in d179c06. 249
  Kotlin and 1100 Dart tests pass; D1-D3 PASS on the emulators, D4 PASS on the nova 5T, D5 partly
- **Date:** 2026-12-23
- **Level:** C for the code; this document is level A
- **Finding:** F76 (MEDIUM proposed; native Kotlin, prayer vibrate window). Found during the F57 device checks
- **Related:** F51s (`fix-silent-restore-focus.md`), F56 (`fix-silent-restore-focus-running.md`)

## Problem

Focus Mode turns Do Not Disturb (DND) on. When an adhan fires during the session, DND goes off and stays off until the
session ends; only vibrate is left, so notifications can interrupt Focus again.

## Cause (VERIFIED)

1. `FocusModeService.enableSilentMode` sets `INTERRUPTION_FILTER_PRIORITY`. Android then reports the ringer to apps as
   silent (the "external" mode).
2. At adhan, `PrayerAlarmReceiver.enableSilentModeForPrayer` writes `ringerMode = VIBRATE` (`PrayerAlarmReceiver.kt:861`).
3. Android treats an app moving the ringer from silent to vibrate as a request to leave DND. Its own log:
   `set_ringer_mode_external: com.aura.hala,e:silent->vibrate` with `set_zen_mode: off,ringerModeExternal`.

Nothing turns DND back on during the session: the F56 guard correctly skips the window-end restore while Focus runs.

## Evidence (2026-12-23, debug build of `main` da1c6c5, test adhan)

| Case | Android 12 | Android 14 | Android 16 |
| --- | --- | --- | --- |
| Focus running, adhan | DND 1 -> 0 | DND 1 -> 0 | DND 1 -> 0 |
| User's own DND, no Focus, adhan | 1 -> 0 | 1 -> 0 | stays 1 |
| Same, at window end | back to 1 | back to 1 | stays 1, ringer left on vibrate (was normal) |

- The window end was triggered by hand (`SilentOffReceiver` broadcast), not by waiting 20 minutes. The Android 12 and 14
  runs of the user-DND case started with the ringer already on vibrate.
- nova 5T (Android 10, EMUI): earlier recording (`ringer.txt`, 16:05, Focus + adhan) shows DND staying 1. That phone did
  not show the bug, so it cannot prove the fix. Other real phones: UNKNOWN.

So the problem is wider than Focus: on Android 12 and 14 the adhan also switches off DND the user turned on.

## Options

### A (recommended): do not start the vibrate window while DND is on

At the top of `enableSilentModeForPrayer`, read `NotificationManager.currentInterruptionFilter`. When DND is on
(`PRIORITY`, `ALARMS` or `NONE`), log it and return: no ringer save, no vibrate, no flag, no restore alarm. DND already
keeps the phone quiet. `ALL` and `UNKNOWN` behave as today.

- Covers Focus and the user's own DND. The stale "saved ringer 0" behind F51s and F56 is no longer written in this case.
- The adhan sound, notification and full screen are not part of this function and do not change.
- "Stop vibration" / "Keep vibrate" are not shown for that adhan, because no window was started.
- Cost: if Focus or DND ends inside the 20 minutes, the rest of the window is not on vibrate. For Focus this is already
  the case today (it restores its own saved mode when it ends).
- Same guard for the "Keep vibrate" button (`extendSilentMode`, `ToggleSilentModeReceiver.kt:139`), which makes the same
  write: with DND on, keep the existing window handling but skip the ringer write.

### B: let the write happen, then turn DND back on

Short gap without DND at every adhan, needs policy access, and on Android 12/14 would have to remember the exact filter
the user had. Not recommended.

### C: skip only when a Focus session runs

Smaller, but leaves the user's own DND being switched off. Not recommended.

## Decisions (owner, 2026-12-23): 1 = Option A, 2 = yes, guard "Keep vibrate" too

1. Option A, B or C?
2. If A: also guard the "Keep vibrate" button? (recommended: yes)

## Files (Option A)

- `PrayerAlarmReceiver.kt` (edit-carefully file: one early return in `enableSilentModeForPrayer`)
- `ToggleSilentModeReceiver.kt` (guard in `extendSilentMode`)
- `SilentModeState.kt` (new pure function `isDndOn(filter)`)
- Tests: extend `SilentRestoreTest.kt`; its T3 pins on the prayer save stay valid
- Docs: `.project-docs/modules/notifications-native.md`

Contracts: no change to prefs keys, notification IDs, channels, MethodChannels, intent extras or log tags.

## Tests

- T1 (pure): `ALL` and `UNKNOWN` -> not DND; `PRIORITY`, `ALARMS`, `NONE` -> DND.
- T2 (source-text): the guard comes before the ringer save and the vibrate write in `enableSilentModeForPrayer`.
- T3 (source-text): `extendSilentMode` checks before its write.

## Device check

| Step | Description |
| --- | --- |
| D1 | Android 12, 14, 16 emulators: Focus, then adhan: `zen_mode` stays 1; after Focus ends ringer and DND are as before it |
| D2 | User's own DND, then adhan: `zen_mode` stays 1 and the ringer is unchanged, also after 20 minutes |
| D3 | No DND, no Focus: vibrate at adhan, normal again after the window (regression) |
| D4 | The adhan is still heard under Focus DND. Android 16 played it unmuted with user DND on (`mutedState:none`); under Focus DND, and with a DND setting that blocks media, it is UNVERIFIED |
| D5 | nova 5T: D1 and D3 as regression |

### Results 2026-12-23 (run by Claude, debug build with the fix, emulators Android 12, 14, 16)

| Step | Result |
| --- | --- |
| D1 | PASS on all three: Focus + adhan keeps `zen_mode` 1; after a 1-minute Focus ringer 2 and DND 0, as before it. Same steps on the old app (2026-12-08 build, Android 14): DND 1 -> 0 |
| D2 | PASS on all three: DND and ringer unchanged, no restore alarm armed. Window end sent by hand (`SilentOffReceiver`), 20 minutes not waited |
| D3 | PASS on all three: normal -> vibrate -> normal. Window end sent by hand |
| Keep vibrate with DND on | PASS on all three: DND stays 1 (button broadcast, not a tap) |
| D4 | PASS on the nova 5T: the owner heard the adhan during Focus with DND on. Emulators: the adhan player is running under Focus DND on all three, and Android 14 and 16 report `mutedState:none`; a DND setting that blocks media NOT tested |
| D5 | PARTLY (nova 5T, debug build, guest mode): D1 PASS, DND stayed 1 during the adhan, ringer 2 and DND 0 after Focus. D3 NOT run |

## Not in scope, noticed while reading (UNVERIFIED)

Focus started inside a vibrate window saves "vibrate" as the user's mode. The window end is then skipped (F56) and Focus
restores vibrate when it ends, so the phone may stay on vibrate. Needs its own check.
