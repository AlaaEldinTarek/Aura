# Fix: end of the prayer vibrate window overwrites a Focus session that is still running (F56)

- **Status:** Draft, not reviewed. Needs owner decisions (below) and the phrase "approve phase F56" before any code.
- **Date:** 2026-12-07
- **Level:** C for the code; this document is level A
- **Finding:** F56 (follow-up to F51s, `fix-silent-restore-focus.md`). Found by F51s device check D5 step 3
- **Branch for code:** `fix/f56-silent-restore-focus-running` (from `main`)

## Problem

F51s (Option A) restores the saved ringer mode only while the phone is still in vibrate. That covers "Focus ended
before the window ended". It does not cover "Focus still running when the window ends".

Sequence (VERIFIED by logcat on the nova 5T and reproduced on the Android 14 emulator, 2026-12-07):

1. Focus session running: DND priority on, the app reads `ringerMode` as 0 (silent) while the stored mode is normal.
2. Adhan: `PrayerAlarmReceiver` saves ringer 0 ("Saved ringer mode: 0"), sets vibrate, schedules the restore.
3. Window end (20 min): `SilentOffReceiver` sees the mode is still vibrate, so F51s lets the restore run and it writes
   the stale 0. With policy access this turns DND on (total silence) while Focus is still running.
4. Focus ends: it restores its own saved mode.

Emulator run: adhan 16:36:00, window end 16:56:00 ("Restored ringer mode to: 0"), Focus end 17:00:00 (ringer 2, zen off).
The end state is correct only because Focus ends later. Device check D5 expects the window end to change nothing while
Focus runs; it does not.

## Options

### A (recommended): skip the restore while a Focus session is running

`restoreRingerMode` also skips when a Focus session is active. Signal: the `aura_focus_state` prefs file, which
`FocusModeService.saveFocusState` fills (`started_at` etc.) and `clearFocusState` empties when the session ends
(`FocusModeService.kt:288-304`). Unlike `FocusModeService.isRunning` it survives a process restart.
- New pure function in `SilentModeState`, e.g. `shouldRestoreRingerMode(currentRingerMode, focusActive)`; the receiver
  reads the prefs and passes the flag. The existing F51s tests keep passing with `focusActive = false`.
- The skip path also leaves `is_silent_active` cleared and notifications cancelled as today (only the ringer write is
  skipped).
- Applies to both paths (end of window and "Stop Vibrate") for consistency with F51s decision 2.
- Risk: a stale `aura_focus_state` after a crash would suppress every later restore. Mitigation: treat the file as active
  only when `started_at + duration_minutes` is still in the future (needs both fields, both already saved).

### B: stop saving the stale 0 at adhan

Touches `PrayerAlarmReceiver.kt` (edit-carefully file) and needs a Focus-active signal there too. Not recommended.

### C: leave it

Harmless when Focus ends later (as in the emulator run), but total silence while Focus runs and breaks D5. Not recommended.

## Open decisions (owner)

1. Option A, B or C?
2. If A: also apply to the "Stop Vibrate" button, or only to the automatic end of window?
3. Priority: P2 (as listed in `work-queue.md`) or deferred?

## Files (Option A, estimate)

- `android/app/src/main/kotlin/com/aura/hala/ToggleSilentModeReceiver.kt` (`restoreRingerMode`)
- `android/app/src/main/kotlin/com/aura/hala/SilentModeState.kt`
- `android/app/src/test/kotlin/com/aura/hala/SilentRestoreTest.kt` (extend)
- Docs: `.project-docs/modules/notifications-native.md`

## Tests and device check

- Pure table: (vibrate, focus on) skip; (vibrate, focus off) restore; (normal/silent, any) skip.
- Source-text: the receiver reads `aura_focus_state` and passes the flag before writing `ringerMode`.
- Device: repeat F51s D5 (Focus longer than the window). Pass: the window end logs a skip, ringer/zen unchanged until
  Focus ends, then the original mode returns.
