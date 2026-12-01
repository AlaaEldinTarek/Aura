# Fix: prayer vibrate window leaves the phone silent after a Focus Mode session

- **Status:** Draft. Option A chosen by the owner 2026-11-30 (decision 1); decision 2 decided (both paths); decision 3 decided (F51s). All owner decisions closed. Phase F51s approved by the owner 2026-11-30 ("approve phase F51s"); implemented on `fix/silent-restore` e01e352 (9 new tests, 195 app unit tests pass). NOT yet device-checked (D1-D5).
- **Date:** 2026-11-30
- **Level:** C for the code (needs this spec approved and the phrase "approve phase <name>"); this document is level A
- **Branch:** `fix/silent-restore` (to be created from `main`)
- **Finding:** F51s (MEDIUM; native Kotlin, silent-window restore). Picked 2026-11-30 as the next free letter in the F51 family: F51a to F51r are used, and F51s appears nowhere in `.project-docs`, `docs`, the Kotlin or the Dart code (VERIFIED by search). Not yet listed in `reference/findings.md`
- **Line references:** based on `fix/f51f` 11090cb; re-check against `main` before coding
- **Terminology:** "prayer vibrate window" = the vibrate period that `PrayerAlarmReceiver` starts at azan when the
  user setting "silent mode" is on (default 20 min, `silent_mode_duration`)

--------------------------------------------------------------------------------

## Problem

At azan the prayer code saves the current ringer mode, switches the phone to vibrate, and schedules
`SilentOffReceiver` to put the saved mode back when the window ends. When a Focus Mode session is running at azan
time, the mode it saves is not the user's real mode, so the phone ends up silent after the window.

Code path (VERIFIED by reading the code):

1. `PrayerAlarmReceiver.enableSilentModeForPrayer` (`PrayerAlarmReceiver.kt:828-873`) writes
   `audioManager.ringerMode` to `saved_ringer_mode` in the `aura_silent_mode` prefs (`:844-849`), sets
   `RINGER_MODE_VIBRATE` (`:856`), sets `is_silent_active`, and schedules the restore at the end time (`:872`).
2. `FocusModeService.enableSilentMode` (`FocusModeService.kt:480-501`) saves the ringer mode and the DND filter, then
   sets the DND filter to priority (when policy access is granted) or the ringer to vibrate (fallback). It restores both
   when the session ends (`restoreSoundMode`, `:507-519`).
3. `SilentOffReceiver.onReceive` (`ToggleSilentModeReceiver.kt:327-359`) calls `restoreRingerMode`
   (`ToggleSilentModeReceiver.kt:389-402`), which sets `audioManager.ringerMode` to the saved value with no check of the
   current mode.

**Evidence (nova 5T, 2026-11-30, release APK of `fix/f51f` 11090cb):**

| Time | Event | Label |
| --- | --- | --- |
| 11:42:00.088 | `PrayerAlarmReceiver`: "Saved ringer mode: 0" (0 = silent), then `setRingerMode 1` (vibrate); restore scheduled for 12:02 | VERIFIED (logcat) |
| 11:42:55 | Focus Mode ended (probably the three-volume-up exit); `setRingerMode 0` then `2`, "[FOCUS] Sound mode restored" (normal) | VERIFIED (logcat) |
| 12:02 | `SilentOffReceiver` should restore the saved 0 | UNVERIFIED: no log (my capture ended 11:46; the phone log buffer no longer reached 12:02) |
| 12:30 and 12:31 | Phone read `mode_ringer = 0`, `zen_mode = 0` (silent, DND off); the owner set it back to normal by hand at about 12:48 (`mode_ringer = 2`) | VERIFIED (`adb shell settings get global`) |

**Second run (Asr, 2026-11-30 14:43, ringer sampled every 3 s):**

| Time | Event | Label |
| --- | --- | --- |
| 14:42:39 | `settings get global mode_ringer` = 2 (normal), `zen_mode` = 1 (DND priority, set by Focus) | VERIFIED (`ringer.txt`) |
| 14:43:00.069 | `PrayerAlarmReceiver`: "Saved ringer mode: 0" while the setting still read 2; ZenLog `set_ringer_mode_external: silent->vibrate, internal: normal->vibrate`; restore scheduled for 15:03 | VERIFIED (logcat) |
| 14:43:01-14:55:00 | `mode_ringer` = 1 (vibrate), `zen_mode` = 1 | VERIFIED (`ringer.txt`) |
| 14:55:01 | Focus ended: `mode_ringer` = 2, `zen_mode` = 0 (Focus restored its own saved mode) | VERIFIED (`ringer.txt`) |
| 15:03:02 | `mode_ringer` went 2 -> 0 (silent), `zen_mode` 0, no Focus running; it stayed 0 until at least 15:04:59 | VERIFIED (`ringer.txt`). The `SilentOffReceiver` log line itself is UNVERIFIED (not in the phone log buffer); the time matches the scheduled 15:03 restore exactly |

This settles the 11:42 question: under Focus's DND the app's `ringerMode` reads 0 (silent, the "external" mode) while
the stored setting is 2. The prayer code saves the 0, so the end-of-window restore writes silent. Cause of the 0 is
now VERIFIED from the log, and the end result is reproduced: the phone went silent at 15:03:02 by itself.

The state at 12:30 matches the restore of the stale 0. That the 12:02 restore caused it is the likely cause, not proven.

**Not established:**

- Why the prayer code reads 0 at azan: VERIFIED by the 14:43 ZenLog line (external mode silent, internal normal under DND priority). `FocusModeActivity.kt` (13 ringer references) still unread.
- UNKNOWN: whether other restore sites (`MainActivity.kt`, `PrayerBootReceiver.kt`, `SilentModeAutomation.kt`,
  `ToggleSilentModeReceiver.kt` lines 84-91 and 199) share the same flaw. They were not read. See "Before coding".
- The incoming call the owner took at 11:42 may have touched the sound mode too (UNVERIFIED, no log).

**User impact:** after a Focus session that overlaps azan, the phone can stay silent when the vibrate window ends, so
the user can miss calls and alarms until they notice.

--------------------------------------------------------------------------------

## Goals

1. After the prayer vibrate window ends, the phone is in the mode the user had before the Focus session and the
   window, not in a mode that only existed because of Focus Mode.
2. No change to the normal case (no Focus session): vibrate during the window, previous mode back at the end.
3. `PrayerAlarmReceiver.kt` (an "edit carefully" file) is not touched.

## Non-goals

- No change to when the adhan fires, to notification IDs or channels, to prefs key names, to MethodChannels or to
  Firestore paths.
- No change to the Focus Mode screen, its timer or its relaunch logic (that is F51f, `fix-f51f.md`).
- No redesign of the silent-mode feature, its settings or its notification buttons.

--------------------------------------------------------------------------------

## Options

### A — Restore only if the phone is still in the mode the prayer code set (recommended)

`restoreRingerMode` first reads the current ringer mode. It restores the saved mode only when the current mode is
still vibrate (the mode the prayer code set). Otherwise something else (Focus Mode, the user, another app) changed the
mode after the window started, and the prayer code leaves it alone and logs that it did.

- Incident replayed: at 12:02 the mode is normal (Focus restored it at 11:42:55), so no restore, so the phone stays
  normal. The stale 0 is never written.
- No Focus session: the mode is still vibrate at the end, so the saved mode is restored as today.
- Focus still running at the end of the window: Focus restores its own saved mode when it ends; the prayer code does
  not overwrite it.
- Cost: if the user deliberately changes the mode during the window, the end of the window no longer overrides that
  choice. That is arguably better than today.
- The decision is one pure function in `SilentModeState` (the existing pure-logic object, already unit tested), so it
  can be tested without a device. Only `ToggleSilentModeReceiver.kt` and `SilentModeState.kt` change.

### B — Do not save the mode while Focus Mode runs; use Focus's saved mode

Prayer code asks "is Focus active" and, if so, saves Focus's own saved mode instead. More coupling between two
features and two prefs files that both use the key name `saved_ringer_mode`; needs a reliable "Focus active" signal
that does not exist today (UNVERIFIED). Touches `PrayerAlarmReceiver.kt`. Not recommended.

### C — Leave as is

The phone can stay silent after a Focus session that overlapped azan. Not recommended.

--------------------------------------------------------------------------------

## Open decisions (owner)

1. ~~Option A, B or C?~~ **Decided 2026-11-30: Option A** (restore only if the phone is still in vibrate). B and C are out of scope.
2. ~~Should the "only if still vibrate" check also apply to the immediate restore from the notification "Stop Vibrate" button?~~ **Decided 2026-11-30: yes, both paths** (the automatic end-of-window restore and the "Stop Vibrate" button). Before coding, read how the button path reaches `restoreRingerMode` (UNVERIFIED that it does).
3. ~~Finding ID for this problem.~~ **Decided 2026-11-30: F51s** (picked by Claude at the owner's request).

## Before coding (read-only, needed to finish the spec)

- Read every writer of the ringer mode and every reader of `saved_ringer_mode` in `MainActivity.kt`,
  `PrayerBootReceiver.kt`, `SilentModeAutomation.kt`, `ToggleSilentModeReceiver.kt` (lines 84-91, 199) and
  `FocusModeActivity.kt`, and add the verdicts to "Files".
- Read the capture of the 2026-11-30 14:43 Asr rerun (`ringer.txt` samples the ringer every 3 s from 14:30): it shows
  the ringer value before, during and after Focus plus the prayer window with the phone in normal mode. Add it to the
  evidence table.

## Files (Option A, estimate)

- `android/app/src/main/kotlin/com/aura/hala/ToggleSilentModeReceiver.kt` (`restoreRingerMode`)
- `android/app/src/main/kotlin/com/aura/hala/SilentModeState.kt` (new pure function)
- Tests: new `android/app/src/test/kotlin/com/aura/hala/SilentRestoreTest.kt` (or extend the existing
  `SilentModeState` test file; check its name before coding)
- Docs: `.project-docs/modules/notifications-native.md`

## Contract check

| Contract | Verdict |
| --- | --- |
| Prefs keys (`aura_silent_mode`: `saved_ringer_mode`, `is_silent_active`, `silent_end_time`) | Unchanged (read and written as today) |
| Notification IDs, channels, MethodChannels, intent extras | Not touched |
| Log tags | `SilentOffReceiver` tag kept; one new log line (the skip) with the same tag and emoji style |
| `PrayerAlarmReceiver.kt`, `DailySummaryReceiver.kt`, `prayer_times_*` | Not touched |

## Tests

- T1 (pure): `SilentModeState` function with a table: current vibrate -> restore; current normal -> skip; current
  silent -> skip.
- T2 (source-text): `restoreRingerMode` calls the function before writing `ringerMode`, and the skip path logs and does
  not write.
- T3 (source-text): `PrayerAlarmReceiver.kt` still contains the existing save at `enableSilentModeForPrayer` (the fix
  must not move it).

Runtime behaviour is carried by the device checks.

## Device check

| Step | Description |
| --- | --- |
| D1 | Phone in normal mode. Focus task (15 min) covering the next adhan, silent-mode setting on, window 20 min. After the window ends the ringer is still normal. Keep the ringer logger (`settings get global mode_ringer`, every 3 s) running |
| D2 | Same with no Focus task: vibrate during the window, normal at the end (regression) |
| D3 | Phone in vibrate before the adhan: still vibrate after the window |
| D4 | Notification "Stop Vibrate" during the window with the phone still in vibrate: returns to normal immediately. With the phone already in normal (Focus restored it): stays normal |
| D5 | Focus session longer than the window (60 min): the end of the window changes nothing; ending Focus restores the original mode |

## Implementation verdicts (2026-11-30, `fix/silent-restore` e01e352)

Read before coding: every ringer writer and every reader of `saved_ringer_mode` in the Kotlin code (VERIFIED by search).

| Site | Verdict |
| --- | --- |
| `ToggleSilentModeReceiver.kt` `restoreRingerMode` (top-level) | Fixed. Used by both the "Stop Vibrate" button (`:135`) and `SilentOffReceiver` (`:335`), so both paths are covered |
| `ToggleSilentModeReceiver.kt:84-91, :199` | Writers of vibrate / the save; unchanged |
| `PrayerAlarmReceiver.kt:847-856` | The save; unchanged (T3 pins it) |
| `PrayerBootReceiver.kt:43-46` | Restores the saved mode after a reboot while the flag is on; NOT changed (outside the approved scope; after a reboot the mode is not Focus-held). UNVERIFIED whether it can read the same stale 0 |
| `SilentModeAutomation.kt:76-84` `cancelAll` restore | NOT changed; its caller was not found by search (UNVERIFIED unused: "not found by search" is not "unused") |
| `MainActivity.kt:253,259` | Channel get/set of the ringer mode for Dart; unrelated |
| `FocusModeService.kt` (own save/restore) and `FocusModeActivity.kt` | Focus's own mode, separate prefs; unchanged |

**Tests:** `SilentRestoreTest` (T1 pure table, T2 source-text order and skip path, both paths, T3 prayer save unchanged). Run: `:app:testDebugUnitTest` 195 tests, 0 failures. Device checks D1-D5 NOT run.

## Review log

- 2026-11-30: owner chose Option A (decision 1). Decision 2 decided the same day: the check applies to both paths. Decision 3 closed: F51s. All owner decisions closed.
- 2026-11-30: drafted from the 11:42 S28 run and a read of the three restore functions. Not reviewed (no EGM review, no
  second reader). The owner's decisions above are open.
- 2026-11-30: owner approved phase F51s. Implemented on `fix/silent-restore` (e01e352). Device checks pending.
- 2026-11-30: owner deferred the device checks D1-D5 ("maybe another time"). F51s is built, installed (1.1.0+60, `fix/silent-restore` e01e352) and unit tested only. Check it the next time a Focus session overlaps an adhan (read `mode_ringer` around the window).
