# Fix adhan-stop — the Windows tray "Stop Adhan" item and the 30 s stop timeout

- **Status:** Decisions made 2026-12-01 (all four as recommended) — awaiting "approve phase adhan-stop".
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and "approve phase adhan-stop"); this document is level A
- **Branch:** `fix/adhan-stop` (to be created from `main`)
- **Platform:** Windows desktop only (also macOS/Linux by construction, not tested). Android is not touched.
- **Source:** follow-up of `docs/designs/desktop-single-adhan-popup.md` ("A2 step 6 result", "Follow-ups"); `reference/findings.md:135`
- **Line references:** based on `main` 9dbabc3 (2026-11-30)
- **Terminology:** F## = finding, S## = device check. Marks: VERIFIED (read in code or in a captured log), REPORTED (told by the owner), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## Problem

Two symptoms were seen in the A2 run (2026-11-16, Windows release build, PID 4608), both on the desktop adhan:

1. **The tray menu item "Stop Adhan" never stays.** It is added and removed again within the same second.
   `menu click: stop_adhan` appeared 0 times in 15 test clicks (VERIFIED in the log, desktop-single-adhan-popup.md).
2. **Every stop from a toast button logs a 30 s timeout** about 30 s after the press:
   `DesktopAdhanService: Error stopping adhan - TimeoutException after 0:00:30.000000: Future not completed` (VERIFIED in
   the log). The sound itself stops (REPORTED by the owner).

Why it matters: the adhan toast fades to the Notification Center after a few seconds. If notifications are off or Do Not
Disturb hides it, nothing on screen can stop the adhan (an accepted limit of A1, owner 2026-11-16). A working tray item
would close that gap.

Note on testing: since PR #40 the tray "Test Notification" item is hidden in release builds (VERIFIED, `STATE.md`). A
release build can only be checked at a real prayer time; use a debug build (`flutter run -d windows`) for the checks below.

--------------------------------------------------------------------------------

## Diagnosis (read-only, static)

All of this is from the source and the package code in the pub cache. No Windows run was done for this spec.

### Cause 1 — the tray flag flips back as soon as playback starts (VERIFIED in code)

- `desktop_prayer_scheduler.dart:121-123` (real prayer) and `:146-148` (test): `await setAdhanPlaying(true)`, `await
  DesktopAdhanService.instance.playAdhan(...)`, `await setAdhanPlaying(false)`.
- `DesktopAdhanService.playAdhan` (`desktop_adhan_service.dart:41, 47`) returns after `await _player.play(...)`, which
  returns when playback has started, not when it ends (`audioplayers` `play`; the end is reported on
  `onPlayerComplete`, `audioplayer.dart:158-166`).
- So `_adhanPlaying` is true for a few milliseconds, the menu is rebuilt twice (`desktop_tray_service.dart:103-107`,
  `:180-190`), and the item is gone while the adhan plays. This matches the log (two `menu rebuilt` lines around each
  `Playing bundled adhan` line).
- Whether the item works when it stays on screen is UNVERIFIED: it was never on screen long enough to be clicked. The
  click path has a once-per-click guard (`_stopAdhanFromMenu`, `:250-257`) built for the tray plugin's double report.

### Cause 2 — `stop()` seeks a player whose source was just released (VERIFIED in code; runtime UNVERIFIED)

- `DesktopAdhanService.stop` (`desktop_adhan_service.dart:54-61`) does `await _player.stop()` and then `await
  _player.seek(Duration.zero)`.
- `AudioPlayer.seek` (`audioplayers-6.6.0 audioplayer.dart:293-304`) waits for the `onSeekComplete` event with a 30 s
  timeout (`seekingTimeout`, `:23`). A `TimeoutException` without a message reads "Future not completed", which is the
  exact text in the log.
- The player uses the default `ReleaseMode.release` (`audioplayer.dart:59`; the project never calls `setReleaseMode`,
  VERIFIED by search). On Windows, `AudioPlayer::Stop` then calls `ReleaseMediaSource()` (`audioplayers_windows-4.3.0
  audio_player.cpp:275-282` and `:224-231`), which drops the source. The later seek calls `SetCurrentTime` on an engine without a
  source; the "seeked" event (`MF_MEDIA_ENGINE_EVENT_SEEKED`, `MediaEngineWrapper.cpp:88`) is the only thing that
  completes the seek, so it never completes and the 30 s timer fires.
- The 30 s delay is the library default; the sound stops at once because `_player.stop()` already ran. That fits the
  REPORTED "stops in under 1 s" and the VERIFIED log line 30 s later.
- The seek is not needed: with `ReleaseMode.release` the next `play(...)` sets a new source and starts from 0.
  UNVERIFIED on the device: that the missing event is really the cause (no run with the seek removed yet).
- Side effect today: `stop()` stays pending for 30 s. The callers do not await it (VERIFIED:
  `desktop_notification_service.dart:334-336`, `desktop_tray_service.dart:255`, `main_wrapper_screen.dart:1309, :1329`),
  so the only visible effect is the error line. Whether a new `playAdhan` started inside those 30 s is affected by the
  pending seek is UNVERIFIED (D6 checks a second adhan).

--------------------------------------------------------------------------------

## Fix (phase adhan-stop, two commits)

### Commit 1 — remove the useless seek (timeout)

`desktop_adhan_service.dart`:

```dart
Future<void> stop() async {
  try {
    await _player.stop();
  } catch (e) {
    debugPrint('DesktopAdhanService: Error stopping adhan - $e');
  }
}
```

The `seek(Duration.zero)` line is removed. Nothing else in `stop()` changes. The play path is not touched.

### Commit 2 — drive the tray item from the real player state

Option A (recommended): the adhan service reports its own state; the tray follows it; the scheduler stops setting the flag.

1. `DesktopAdhanService` gets `final ValueNotifier<bool> isPlaying = ValueNotifier(false);` and, in `initialize()`
   (once), `_player.onPlayerStateChanged.listen((s) => isPlaying.value = s == PlayerState.playing)`. `audioplayers`
   emits `playing` when playback starts, `stopped` after `stop()`, and `completed` when the file ends
   (`audioplayer.dart:74-80, :158-160`). A source file that is missing or fails to play never reaches `playing`.
2. `DesktopTrayService.initialize()` adds a listener on `DesktopAdhanService.instance.isPlaying` that calls the existing
   `setAdhanPlaying(value)`. `setAdhanPlaying`, `_rebuildMenu`, the stable menu-item ids and `_stopAdhanFromMenu` stay
   as they are (the menu is only resent when the label or the flag changes, `desktop_tray_service.dart:180-190`).
3. `desktop_prayer_scheduler.dart`: the four `setAdhanPlaying` lines (`:121`, `:123`, `:146`, `:148`) are removed. The
   scheduler no longer needs to know about the tray for this.

Option B (smaller, not recommended): the scheduler awaits `onPlayerComplete` before `setAdhanPlaying(false)`. It keeps
the flag in two places, holds the scheduler timer callback open for the whole adhan, and misses a stop from a toast
(the flag would stay true until the file ends).

Why A: one source of truth (the player), the item also disappears when the adhan is stopped from a toast, and the
natural end is handled.

### Not changed

Toast code, `SameTurnGuard`, the stable menu items, `fireTestAdhan` (other than the two removed lines), the Android
`AdhanPlayerService`, contracts, prefs keys, translations. No new UI string (the item label "🔇 Stop Adhan" is the
existing one).

--------------------------------------------------------------------------------

## Files

- `lib/core/services/desktop_adhan_service.dart` (both commits)
- `lib/core/services/desktop_tray_service.dart` (commit 2, one listener in `initialize`)
- `lib/core/services/desktop_prayer_scheduler.dart` (commit 2, four lines removed)
- new `test/core/services/adhan_stop_source_test.dart`
- docs after the code: `.project-docs/modules/desktop.md` (one line), `lib/core/services/README.md` if its table changes

## Tests (written first)

The player cannot be built in a unit test (plugin channel), so these are source-text tests in the style of
`test/features/main/f34d_source_test.dart`:

- T1: `DesktopAdhanService.stop` contains `_player.stop()` and does not contain `seek(`.
- T2: `DesktopAdhanService` exposes `isPlaying` and listens to `onPlayerStateChanged`.
- T3: `desktop_prayer_scheduler.dart` does not contain `setAdhanPlaying`.
- T4: `DesktopTrayService.initialize` listens to `DesktopAdhanService.instance.isPlaying` and calls `setAdhanPlaying`.
- Existing `flutter test` and `flutter analyze` must still pass (pass/fail and error lines only).

## Verification and device checks (owner-observed, Windows debug build)

- Build both targets, as the desktop rule requires: `flutter build windows` (see `modules/desktop.md`; NuGet note in
  memory) and `flutter build apk --release --obfuscate --split-debug-info=build/debug-info` (Android is not changed;
  the build only proves nothing broke). Not run until approved.
- D1: tray "Test Notification" (debug build): the toast and the sound start, the tray menu shows "Stop Adhan" and it
  stays while the sound plays.
- D2: click the tray "Stop Adhan": the sound stops at once, the item disappears, the log has `menu click: stop_adhan`
  once and no `TimeoutException`.
- D3: let the adhan play to its end without touching anything: the item disappears when the sound ends.
- D4: stop from the toast button "Stop Adhan": the sound stops, the tray item disappears, and 30 s later the log has no
  `Error stopping adhan` line.
- D5: press "Prayed ✓" on the toast: same as D4.
- D6: Test Notification twice in a row: the second adhan starts and plays from the start (no leftover position).

Not run until approved: all of D1-D6, both builds, `flutter test`.

--------------------------------------------------------------------------------

## Risks

- **Menu rebuild while the menu is open.** The tray plugin matches a click by item id; `_rebuildMenu` is skipped when the
  label and flag are unchanged, and the item objects are reused (ids stable, `tray-quit-fix.md` T2b). A rebuild can
  still happen if the next-prayer label changes while the adhan plays (the next prayer switches around adhan time), so
  one click during that second could be lost. UNVERIFIED; D2 checks it.
- **State event timing.** `playing` may arrive a moment after `play()` returns; the item then appears a moment later.
  Harmless.
- **`audioplayers` upgrade** (6.6.0 locked; a newer 6.7.1 is in the pub cache): this fix reads the player state and
  does not depend on the seek behavior, so an upgrade is not blocked.
- **macOS and Linux** use other plugin code (not read). The change is platform-neutral Dart; those platforms are not
  tested and not supported targets here (iOS is disabled too).
- A missing or unreadable adhan file: `playAdhan` logs the error and the state never becomes `playing`, so no tray item
  appears (today the item flickers). Intended.

--------------------------------------------------------------------------------

## Decisions (owner)

**Answered 2026-12-01: all four as recommended** (1 one branch, two commits; 2 Option A, player state; 3 skip the
reproduction; 4 the A1 limit stays until D2 is observed).

1. **One branch with two commits, or two branches?** The timeout fix is a one-line removal on the same stop path.
   Recommended: one branch `fix/adhan-stop`, commit 1 (timeout), commit 2 (tray).
2. **Tray fix: Option A (player state) or B (scheduler waits for the end)?** Recommended: A.
3. **Reproduce the timeout before fixing?** A run on the current build with the toast "Stop Adhan" would show the 30 s
   line again (it was seen once, 2026-11-16). Recommended: skip; D4 after the fix is the proof (no line 30 s later).
4. **Remove the "no toast, no control" limit from the A1 spec after D2 passes?** It stays as written until D2 is
   observed.
