# Fix: task reminder card stays on the lock screen after "Done" in Focus Mode

- **Status:** Draft, unreviewed. Option A chosen by the owner 2026-11-30 (decision 1); decisions 2 and 3 still open. Code is NOT approved and not written; the phrase "approve phase <name>" is still needed. Nothing in this document is an approval of a fix.
- **Date:** 2026-11-30
- **Level:** C for the code (needs this spec approved and "approve phase <name>"); this document is level A
- **Branch:** `fix/focus-done-card` (to be created from `main`)
- **Finding:** F51t (proposed; LOW to MEDIUM; native Kotlin + Dart tasks screen). Next free letter after F51s: `F51t` appears nowhere in `.project-docs`, `docs`, `lib` or `android` (VERIFIED by search). Not yet in `reference/findings.md`
- **Line references:** based on `fix/f51f` 11090cb; re-check against `main` before coding
- **Terminology:** "task card" = the native reminder notification (channel `task_reminders`, id `4000 + hash % 1000`, here 4494) with the buttons Done / Remind later. "Focus Done" = the "Yes" answer on the Focus Mode completion question.

--------------------------------------------------------------------------------

## Problem

The owner pressed Done when a Focus session ended (task `AdhanFixTest`, Focus 14:40-14:55 on 2026-11-30) and the task card was still on the lock screen afterwards.

**What the code does on Focus Done (VERIFIED by reading):**

1. `FocusModeActivity.markTaskDone()` (`FocusModeActivity.kt:476-483`) writes `focus_completed_task_id` and `focus_task_was_completed` into the Focus-only prefs file and then finishes. It does not touch the task card.
2. The task is completed only when the Dart side asks for it: `TasksScreen._checkFocusTaskCompleted()` (`tasks_screen.dart:153`, called at `:65` and `:138`) reads `getFocusCompletedTaskId` and calls `toggleTaskCompletion`. This runs only while the Tasks screen is created or resumed. The app was not opened between Focus Done and the lock screen.
3. When a task becomes completed, `TaskService.updateTask` calls `_cancelReminder` (`task_service.dart:430`, `:483`), which cancels notification `4000 + hash % 1000` and the native reminder.

**Evidence (nova 5T, 2026-11-30):**

| Time | Event | Label |
| --- | --- | --- |
| 14:55:03 | `FocusModeActivity` removed | VERIFIED (logcat) |
| about 14:56 | Lock screen shows the Asr notification and the `AdhanFixTest` card ("Task is due now", Done / Remind later) | VERIFIED (owner screenshot) |
| 14:57 | `dumpsys notification`: active record id 4494, channel `task_reminders` | VERIFIED |
| 14:58 | I opened the app and the Tasks tab: `AdhanFixTest` was already struck through under "Completed" | VERIFIED (screenshot) |
| 14:58 to 14:59 | Whether the card was cancelled by that completion | UNVERIFIED: my check counted `id=4494` over the whole dump, which also matches the archive, so it could not tell |
| 14:59:49 | After I deleted the task: no active record 4494 | VERIFIED (`NotificationRecord` count 0) |

**So the likely chain is:** Focus Done only leaves a note; the task and its card are cleaned up when the Tasks screen next opens. That the card then disappears on its own is expected from `updateTask` but not proven.

**Not established:**

- UNVERIFIED which button the owner pressed (the Focus "Yes", or the card's own Done). The phone log no longer reached 14:55.
- UNKNOWN: whether the native Focus code knows the card id. Dart computes it from `String.hashCode`, which Kotlin cannot reproduce, so it would have to come through the Focus intent extras (not read).
- `FocusModeService.kt:220-221` writes the same two prefs when the timer finishes. Same gap (UNVERIFIED that it is reached in the normal flow).
- Side observation: `_checkFocusTaskCompleted` calls `toggleTaskCompletion` without `onlyComplete: true`, while the card's Done and the Tasks widget use "only complete" (`shouldApplyDone`, `pending_task_done.dart:22`). If the task is already completed when Focus Done is applied, it would be un-completed (UNVERIFIED, code reading only).

**User impact:** after a Focus session the card still says "Task is due now" even though the owner already said Done, until the owner opens the Tasks tab. A tap on the stale card's Remind later could re-arm a reminder for a finished task (UNVERIFIED).

--------------------------------------------------------------------------------

## Goals

1. After Focus Done the task card is gone without the user opening the app.
2. Behaviour unchanged for every other path (card Done, widget, Tasks screen, Focus "No").

## Non-goals

- No change to Focus restart options, the early exit, the adhan/azkar pause (F51f) or the silent-mode restore (F51s).
- No new prefs keys, notification IDs, channels or MethodChannels.

## Options

| | Option | Cost | Risk |
| --- | --- | --- | --- |
| A | In `markTaskDone()` (and the timer-finish path in the service) also cancel the task card natively, with the card id passed into Focus through its launch intent | Kotlin: `FocusModeActivity.kt`, `FocusModeReceiver.kt` (extra), the Dart scheduling call that builds the Focus alarm (to send the id) | Touches an intent extra: a native contract, so Dart and Kotlin change together with `contracts/intent-extras.md` |
| B | In `markTaskDone()` hand the task to the existing "pending Done" path (`pending_complete_task_id`, the one the card's Done button uses) | Kotlin only, plus the card id is still needed to remove the card | Same id problem as A; the completion still waits for the app to open |
| C | Leave as is: the card goes when the Tasks screen next opens | none | The card stays visible; the owner reported it |

**Recommendation: A**, after the "Before coding" reads confirm the id can reach Focus. If it cannot, C plus a note in `modules/focus-mode.md`.

## Open decisions (owner)

1. ~~Option A, B or C?~~ **Decided 2026-11-30: Option A** (cancel the card natively at Focus Done). B and C are out of scope. If the "Before coding" reads show the id cannot reach Focus, stop and come back to the owner instead of falling back to C.
2. Should `_checkFocusTaskCompleted` also be switched to "only complete" (the side observation above)? It changes nothing in the normal case and fixes the un-complete edge. Same branch or a separate finding?
3. Finding ID: F51t as proposed, or a tasks-family ID?

## Before coding (read-only)

- Read how `FocusModeReceiver` builds the Focus launch intent and which extras it carries (is a card id or the Dart notification id among them?), and the Dart call that schedules the Focus alarm.
- Verify whether the card clears when the Tasks screen completes the task: repeat the run and read `dumpsys notification` for a `NotificationRecord` with the id after opening the app.
- Read `FocusModeService.kt` around `:220` to see when the timer-finish write runs.
- Read `contracts/intent-extras.md` and `modules/focus-mode.md`.

## Files (Option A, estimate)

- `android/app/src/main/kotlin/com/aura/hala/FocusModeActivity.kt` (`markTaskDone`)
- `android/app/src/main/kotlin/com/aura/hala/FocusModeService.kt` (timer-finish write)
- `android/app/src/main/kotlin/com/aura/hala/FocusModeReceiver.kt` and the Dart Focus scheduling call (only if the id must be passed)
- Docs: `.project-docs/contracts/intent-extras.md`, `.project-docs/modules/focus-mode.md`

## Contract check

| Contract | Verdict |
| --- | --- |
| Prefs keys (`focus_completed_task_id`, `focus_task_was_completed`, `pending_complete_task_id`) | Unchanged |
| Notification IDs and channels | Unchanged; the card is only cancelled, never re-posted |
| Intent extras | A new extra on the Focus launch intent is possible under A: change Kotlin, Dart and `contracts/intent-extras.md` in one commit |
| MethodChannels, Firestore paths, log tags | Not touched |

## Tests

- T1 (source-text): `markTaskDone` cancels the card when an id is present and does nothing extra when it is not.
- T2 (source-text): the Dart Focus scheduling passes the id under the same extra name Kotlin reads.
- T3 (pure, only if decision 2 is yes): `_checkFocusTaskCompleted` leaves an already completed task completed.

Runtime behaviour is carried by the device checks.

## Device check

| Step | Description |
| --- | --- |
| D1 | Focus task due in 2 min, 1 min session. Let it end, press "Yes". Do not open the app: the card is gone from the lock screen |
| D2 | Same, press "No" then "Skip and close": the card behaviour is unchanged from today |
| D3 | Complete the task from the card's Done button, then run Focus on a copy: no un-complete (only with decision 2) |
| D4 | Card Done, widget Done and Tasks screen Done: unchanged |

## Review log

- 2026-11-30: drafted after the S28 Asr rerun. Unreviewed.
- 2026-11-30: owner chose Option A (decision 1). Decisions 2 and 3 open.
