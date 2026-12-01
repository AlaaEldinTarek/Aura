# Fix: task reminder card stays on the lock screen after "Done" in Focus Mode

- **Status:** Phase F51t approved by the owner 2026-11-30 ("approve phase F51t"); implemented on `fix/focus-done-card` 4427578 (8 Kotlin tests, 1 Dart test; 194 app unit tests pass; analyze shows the same 12 existing infos on the touched screen). NOT yet device-checked (D1-D4). Option A (decision 1) and decision 2 (include the only-complete fix) chosen by the owner 2026-11-30; before-coding reads done; decision 3 (ID F51t) proposed, not contested. Code is NOT approved and not written; the phrase "approve phase <name>" is still needed. Nothing in this document is an approval of a fix.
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
- RESOLVED by reading (2026-11-30): the native Focus code does not know the card id (Dart computes it from `String.hashCode`, which Kotlin cannot reproduce, and `FocusModeReceiver` carries no such extra). It does not need it: every task card stores its task id in its own notification extras (`aura_task_card_task_id`, `TaskReminderCard.kt:36-37`), and `TaskReminderCard` already scans `activeNotifications` for marked cards (`shownWhen` `:286`, `refreshShowing` `:307`). Native code can find the card by task id and cancel it, with no new extra.
- `FocusModeService.kt:169-178` (`ACTION_TASK_DONE`) writes the same two prefs: a second explicit "Done" path (not the timer finish, as the first draft said). Same gap, same fix.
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
| A | New `TaskReminderCard.cancelForTask(context, taskId)`: scan the app's active notifications for a card marked `aura_task_card` whose `aura_task_card_task_id` equals the task, and cancel it with `TaskReminderReceiver.cancel(context, sbn.id)` (same call the card's own Done button uses: removes the card and any pending Remind Later alarm). Call it from `FocusModeActivity.markTaskDone()` and the `ACTION_TASK_DONE` branch in `FocusModeService.kt` | Kotlin only: `TaskReminderCard.kt`, `FocusModeActivity.kt`, `FocusModeService.kt` | No new extra, no Dart change, no contract change. Reads extras the card already writes |
| B | In `markTaskDone()` hand the task to the existing "pending Done" path (`pending_complete_task_id`, the one the card's Done button uses) | Kotlin only, plus the card id is still needed to remove the card | Same id problem as A; the completion still waits for the app to open |
| C | Leave as is: the card goes when the Tasks screen next opens | none | The card stays visible; the owner reported it |

**Chosen: A** (owner, 2026-11-30), in the simpler form above found by the "Before coding" reads.

## Open decisions (owner)

1. ~~Option A, B or C?~~ **Decided 2026-11-30: Option A** (cancel the card natively at Focus Done). B and C are out of scope. The id problem is solved without an extra (see "Not established").
2. ~~Should `_checkFocusTaskCompleted` also be switched to "only complete"?~~ **Decided 2026-11-30: yes, include it in this change** (same branch). `tasks_screen.dart` passes `onlyComplete: true`, so a task that is already completed is left completed.
3. Finding ID: **F51t** unless the owner says otherwise (proposed 2026-11-30, no objection so far; not an explicit decision).

## Before coding (read-only) - done 2026-11-30

- DONE: `FocusModeReceiver` builds the Focus intent with `task_id`, title, description, duration and language only; no card id. Solved by the card scan (see "Not established").
- DONE: `FocusModeService.kt` `:169-178` is the second Done path (`ACTION_TASK_DONE`); the timer finish is not a write site.
- STILL OPEN (device only): whether the card clears on its own when the Tasks screen later completes the task (`updateTask` -> `_cancelReminder`). Not needed for Option A; D1 below covers the new path.

## Files (Option A)

- `android/app/src/main/kotlin/com/aura/hala/TaskReminderCard.kt` (new `cancelForTask`; a pure predicate for "this notification is the card of this task" so it can be unit tested)
- `android/app/src/main/kotlin/com/aura/hala/FocusModeActivity.kt` (`markTaskDone`)
- `android/app/src/main/kotlin/com/aura/hala/FocusModeService.kt` (`ACTION_TASK_DONE` branch)
- `lib/features/tasks/tasks_screen.dart` (`_checkFocusTaskCompleted`: pass `onlyComplete: true`; decision 2)
- Test: a pure test for the already-completed rule exists in `shouldApplyDone` (`lib/core/utils/pending_task_done.dart`); T4 pins that the screen uses it through `onlyComplete`
- Docs: `.project-docs/modules/focus-mode.md`

## Contract check

| Contract | Verdict |
| --- | --- |
| Prefs keys (`focus_completed_task_id`, `focus_task_was_completed`, `pending_complete_task_id`) | Unchanged |
| Notification IDs and channels | Unchanged; the card is only cancelled, never re-posted |
| Intent extras | None added. The card's own notification extras (`aura_task_card`, `aura_task_card_task_id`) are read, not changed |
| MethodChannels, Firestore paths, log tags | Not touched |

## Tests

- T1 (pure): the predicate matches a marked card with the same task id; rejects another task id, an unmarked notification and a blank task id.
- T2 (source-text): `markTaskDone` and the `ACTION_TASK_DONE` branch both call `TaskReminderCard.cancelForTask`, inside the existing try/log style, and the existing pref writes stay.
- T3 (source-text): `cancelForTask` cancels through `TaskReminderReceiver.cancel` and only for notifications of this package.
- T4 (Dart source-text, decision 2 is yes): `_checkFocusTaskCompleted` calls `toggleTaskCompletion` with `onlyComplete: true`; with the existing `shouldApplyDone` test this covers "already completed stays completed".

Runtime behaviour is carried by the device checks.

## Device check

| Step | Description |
| --- | --- |
| D1 | Focus task due in 2 min, 1 min session (a short test: no adhan needed). Let it end, press "Yes". Do not open the app: the card is gone from the lock screen |
| D2 | Same, press "No" then "Skip and close": the card behaviour is unchanged from today |
| D3 | Complete the task from the card's Done button, then run Focus on a copy and press Yes: the task stays completed (decision 2) |
| D4 | Card Done, widget Done and Tasks screen Done: unchanged |

## Implementation (2026-11-30, `fix/focus-done-card` 4427578)

- `TaskReminderCard.cancelForTask` + pure `isCardOfTask`; called from `FocusModeActivity.markTaskDone` and the `FocusModeService` `ACTION_TASK_DONE` branch (after the existing pref writes, before `stopFocusMode`).
- `tasks_screen.dart` `_checkFocusTaskCompleted` passes `onlyComplete: true` (decision 2).
- Tests: `TaskCardCancelTest` (T1 matching, T2 both paths and order, T3 package check and cancel call), `test/contracts/f51t_source_test.dart` (T4). Run results: `:app:testDebugUnitTest` 194 tests, 0 failures; the Dart test passes; `flutter analyze` on `tasks_screen.dart`: 12 infos before and after, no errors or warnings.
- Not run: full `flutter test`, device checks D1-D4, any build or install.

## Review log

- 2026-11-30: drafted after the S28 Asr rerun. Unreviewed.
- 2026-11-30: owner chose Option A (decision 1). Decisions 2 and 3 open.
- 2026-11-30: before-coding reads done. Option A simplified (no intent extra, no Dart change). Waiting for decisions 2 and 3 and the phrase "approve phase <name>".
- 2026-11-30: owner decided 2: include the only-complete fix. Waiting for the phrase "approve phase <name>".
- 2026-11-30: owner approved phase F51t. Implemented on `fix/focus-done-card` (4427578). Device checks pending.
