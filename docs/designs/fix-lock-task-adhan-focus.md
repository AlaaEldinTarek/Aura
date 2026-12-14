# Fix: the adhan and azkar screens cannot appear while Focus Mode pins the screen (work-queue "F57")

- **Status:** Draft, not reviewed. Needs owner decisions (below) and the phrase "approve phase <name>" before any code.
- **Date:** 2026-12-07
- **Level:** C for the code; this document is level A
- **Finding ID:** the work-queue line calls this "F57", but `reference/findings.md` already has a closed F57 (split Prayer Calculation dialog, 2026-11-08, `fix-f57-split-dialog.md`). The same clash applies to the queue lines F56-F60 added on 2026-12-07 (findings F56-F60 already exist). This spec uses a file name without the ID; the owner should pick a free ID before the finding is filed
- **Found by:** F51s device check D5, 2026-12-07

## Problem

`FocusModeActivity` pins the screen with `startLockTask()` (`FocusModeActivity.kt:112, :121, :564`) while a session
runs. In lock task mode Android refuses to start activities outside the pinned task. `PrayerAlarmReceiver` launches
`AdhanFullScreenActivity` with `FLAG_ACTIVITY_NEW_TASK` from a receiver (`PrayerAlarmReceiver.kt:671-675`), and
`AzkarAlarmReceiver` / the adhan screen launch `AzkarFullScreenActivity` the same way. Both are blocked.

Evidence (2026-12-07):

| Where | What | Label |
| --- | --- | --- |
| nova 5T, Maghrib adhan during Focus | adhan audible, the adhan screen never shown | VERIFIED (owner/device) |
| emulator, 16:52 | `ActivityTaskManager: Attempted Lock Task Mode violation r=ActivityRecord{... com.aura.hala/.AzkarFullScreenActivity` | VERIFIED (`emu_d5.log`) |

The F51f work (`FocusModeService.isAdhanOrAzkarVisible`, `MAX_PAUSE_MS`) already assumes these screens can come in
front of Focus; under lock task they cannot. Effect: no adhan screen, no "Stop vibrate" buttons on it, no azkar card,
while the adhan audio and the vibrate window still run.

## Options

### A: unpin for the adhan, re-pin afterwards (recommended)

When the adhan fires during a Focus session, Focus calls `stopLockTask()`, lets the adhan (and azkar) screens show,
and calls `startLockTask()` again when both are gone. The pieces already exist: `isAdhanOrAzkarVisible()` and the
monitor that waits for them (F51f).
- The receiver cannot call `stopLockTask()` itself (it must run from the pinned activity). Smallest route: the receiver
  sends an in-app broadcast (or sets a flag the Focus monitor reads) and `FocusModeActivity` unpins before the adhan
  activity starts; the activity launch order needs care (the unpin must land first).
- Risk: a short window with the screen unpinned (touch blocker and the monitor stay on). Re-pin must also run when the
  adhan screen is dismissed by the user and when `MAX_PAUSE_MS` expires.

### B: keep the pin, launch inside the Focus task

Start the adhan activity from `FocusModeActivity` (same task), so lock task allows it. Needs the receiver to hand over
to the activity and the activity to launch with the right flags; `noHistory`/`excludeFromRecents` and `singleTop` on
the adhan activity change how it behaves in another task. Harder to get right, not recommended first.

### C: leave as is (audio only)

Focus wins; the adhan plays but shows nothing. Simplest, but the vibrate-window buttons and the azkar card are lost
during Focus, and F51f's hand-off code has no use.

## Open decisions (owner)

1. What should Focus allow at adhan time: the adhan screen, the azkar screen, both, or neither (Option C)?
2. If A: after the adhan screen, should the pin come back automatically, or stay off for the rest of the session?
3. Finding ID (see the clash above).

## Files (Option A, estimate)

- `FocusModeActivity.kt` (unpin / re-pin around the adhan and azkar screens)
- `FocusModeService.kt` (monitor re-pin hook, reuse of `isAdhanOrAzkarVisible`)
- `PrayerAlarmReceiver.kt` (edit-carefully file: only the hand-off before the activity launch)
- Tests: source-text for the order (unpin before launch, re-pin after) and a pure rule for "when to re-pin"
- Docs: `.project-docs/modules/focus-mode.md`

## Device check

| Step | Description |
| --- | --- |
| D1 | Focus running, adhan fires: the adhan screen shows; Focus stays locked after it is dismissed |
| D2 | Same, then the azkar screen shows and the pin returns after it |
| D3 | Adhan screen left open past `MAX_PAUSE_MS`: Focus re-pins |
| D4 | No Focus session: adhan and azkar behave as today (regression) |

## Owner decisions

- 2026-12-08: Option A (unpin for the adhan and azkar screens, re-pin automatically when both are gone or after `MAX_PAUSE_MS`). Both screens allowed. Finding ID still to pick. Code needs "approve phase <name>" (suggested: f57-p1).
- 2026-12-08: owner approved phase f57-p1. Implemented on `docs/f57-decisions`: `FocusModeActivity.releasePinForOverlay()` (weak reference to the running activity; skips a finished or finishing one; main-thread safe) called by `PrayerAlarmReceiver` and `AzkarAlarmReceiver` right before `startActivity`; the pin returns through the existing `onResume` `startLockTask()` when the monitor relaunches Focus. Kotlin unit tests pass (new `FocusPinReleaseTest`, 6), `flutter test` 1100 pass. Device checks D1-D4 NOT run (emulator only, needs a build).
