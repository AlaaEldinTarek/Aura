# Focus Mode
Verified against code 2026-11-07 (reference/2026-11-07_DRIFT_REPORT.md). Native issues: findings F51f, F51m, F51q.

## Flow
- Task fields: `focusMode` (bool), `focusDurationMinutes` (int, default 25).
- Alarm fires → `FocusModeReceiver` starts `FocusModeService` (overlay) and `FocusModeActivity` separately
  (`startActivity`; no full-screen intent despite its KDoc). The activity calls `startLockTask()`.
- At timer end `onCountdownComplete()` calls `stopLockTask()` and restores sound; "Did you complete?" → Yes stores the
  task id; Flutter reads it via `getFocusCompletedTaskId` and marks the task done.
- Early exit exists and is intended: three quick VOLUME_UP presses end the session before the timer (F52f, fix commit
  `5cedaf3`, S44 PASS on 2026-11-10). `onKeyDown` routes VOLUME_UP to `volumeExitDetector.recordPress()` and calls
  `performExit(isEarly = true)` (`FocusModeActivity.kt:225-228`); BACK/HOME/APP_SWITCH/RECENT_APPS stay swallowed.
  The task form text promising "press volume up 3 times" is correct. See `STATE.md:23`.
- Accessibility auto-click is gone: `AuraAccessibilityService` is gone (class, xml config, string and proguard rule deleted, F51q); `isAccessibilityServiceEnabled`
  always returns false, `requestAccessibilityPermission` is a no-op. `focus_a11y_ever_enabled` removed (bc765f6).

## Native files
- `FocusModeService.kt` — START_STICKY, overlay (TYPE_APPLICATION_OVERLAY, full-screen, not focusable), countdown,
  relaunch monitor, restores its saved ringer mode on destroy. F51f fix (`docs/designs/fix-f51f.md`): while
  `AdhanFullScreenActivity` or `AzkarFullScreenActivity` is visible (`isActivityVisible`, read through
  `FocusModeService.isAdhanOrAzkarVisible()`) the monitor does not relaunch and the touch blocker switches to
  `FLAG_NOT_TOUCHABLE`, for at most `MAX_PAUSE_MS` (20 min); a relaunch needs the focus screen invisible for
  `DEBOUNCE_MS` (500 ms). Device checks S28 rerun and S28b are still pending.
- `FocusModeActivity.kt` — `startLockTask()` / `stopLockTask()` (`onCountdownComplete`, `finishFocusMode`); DND restore
  forces filter ALL + `RINGER_MODE_NORMAL` (F51m).
- `FocusModeReceiver.kt` — alarm entry; its `ACTION_FOCUS_COMPLETE` branch is dead (F51q).
- Channel `com.aura.hala/focus_mode` (in `MainActivity`): `scheduleFocusAlarm`, `cancelFocusAlarm`, `canDrawOverlays`,
  `requestOverlayPermission`, `getFocusCompletedTaskId`, `isAccessibilityServiceEnabled`,
  `requestAccessibilityPermission`, `hasDndAccess`, `requestDndAccess`.

## Prefs
- `${packageName}_preferences` is used ONLY by Focus Mode (native handoff): `focus_completed_task_id`,
  `focus_task_was_completed` (read and cleared by `getFocusCompletedTaskId`).
- **Focus "Done"** (`FocusModeActivity.markTaskDone`, `FocusModeService` `ACTION_TASK_DONE`): saves the completion for the app and
  removes the task's reminder card at once (`TaskReminderCard.cancelForTask`: finds the card by its own extras, cancels via
  `TaskReminderReceiver.cancel`, F51t). The task itself is completed when the Tasks screen next opens, with `onlyComplete: true`.
- `aura_focus_state`: start timestamp (write-only, F51q). `aura_focus_mode` (`completed_task_id`, `completed_at`) is
  written only by the dead branch. See contracts/prefs-keys.md.
