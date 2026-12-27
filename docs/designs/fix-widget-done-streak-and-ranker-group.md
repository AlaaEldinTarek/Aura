# Fix: widget/notification Done sometimes skips the streak; a stray "ranker_group" notification lingers (work-queue "F60")

- **Status:** Draft, not reviewed. Needs owner decisions (below) and the phrase "approve phase <name>" before any code
- **Date:** 2026-12-07
- **Level:** C for the code; this document is level A
- **Finding ID:** the queue calls this "F60", but `findings.md` already has a closed F60 (guest-sync dialog). Pick free IDs before filing; the two parts below are independent and may need two IDs
- **Found by:** F51t device checks D1/D4 on the Android 14 emulator, 2026-12-07

## Part 1: Done from the widget or the reminder skips the streak after a timeout

`_handleWidgetIntent` in `main_wrapper_screen.dart` (about :301-:322) decides whether a Done counts towards the task
streak by reading the task list first: `ref.read(allTasksProvider.future).timeout(3 s)`. When the list is not ready in
3 s it logs `Done streak: task list unavailable, streak unchanged (TimeoutException after 3 s)`, still completes the
task, and skips the streak (VERIFIED in the emulator log, D1). So the user can finish the last open task from the widget
and never get the streak for it; nothing tells them.

Cause (code reading, not yet proven on a device): `allTasksProvider` is an autoDispose `StreamProvider`
(`task_provider.dart:43`). When the app is opened by the widget tap nobody is watching it yet, so `.future` waits for
the first stream emission after a cold start, which can exceed 3 s (guest/offline emulator).

### Options

- **A (recommended): decide the streak from a local read that does not depend on a cold stream.** Use a one-shot read
  of the user's tasks from the same local source `getTasksStream` uses (or the widget's own saved list, which already
  holds today's tasks), with the same 3 s guard as a last resort. Smallest change, keeps the "unknown list = no change"
  rule.
- B: raise the timeout (for example 10 s). One line, but the user waits longer and a slow start still loses the streak.
- C: complete first, then decide the streak from the refreshed list (the completed task is then already closed; the
  rule "last incomplete active task counts" would need to change). Larger behaviour change.
- D: leave as is.

## Part 2: a `ranker_group` summary notification lingers

`dumpsys notification` on the emulator (2026-12-07) shows a notification posted for `com.aura.hala` with id
`2147483647`, tag `ranker_group`, channel `task_reminders`, group key `ranker_group`, while the only real notification
left is the prayer foreground one (id 9999). VERIFIED.

The app never sets a group or that tag: a search of `android/app/src/main` and `lib` for `ranker_group`, `setGroup`
and `groupKey` finds nothing (VERIFIED by search). This is the Android system's automatic group summary for apps that
post several ungrouped notifications. It stays visible after the reminder cards are gone because the foreground
notification keeps the group "alive" (UNVERIFIED on other Android versions and on EMUI).

### Options

- **A: leave it** (it is OS behaviour; harmless but visible as an extra entry in the shade).
- **B: give the reminder notifications their own group key** (`setGroup`) so the system does not auto-group them, and
  give the foreground notification none. Touches every reminder builder; must be device-checked per Android version.
- **C: cancel the summary** when the last reminder is cancelled (`NotificationManager.cancel("ranker_group", 2147483647)`).
  Fragile: a system-posted summary may not be cancellable by the app (UNVERIFIED).

## Open decisions (owner)

1. Part 1: option A, B, C or D?
2. Part 2: is a lingering system summary worth fixing (A leave, B group key, C cancel)?
3. Finding IDs (clash above).

## Files (Part 1 option A, estimate)

- `lib/features/main/main_wrapper_screen.dart` (the read before completing)
- `lib/core/services/task_service.dart` or the widget service (the one-shot read helper)
- Tests: unit test for the streak decision with a missing/late list (the pure helper `streakCountingIds` already exists),
  source-text for the new read before the timeout fallback

## Device check

| Step | Description |
| --- | --- |
| D1 | Emulator, cold start from the Next Task widget Done on the last open task: the streak increments (no "task list unavailable" log) |
| D2 | Done on a task that is not the last: no streak change (regression) |
| D3 | (Part 2, if chosen) after all reminder cards are gone, no `ranker_group` entry remains in `dumpsys notification` |

## Owner decisions

- 2026-12-08: Part 1 = option A (local one-shot read, 3 s guard kept as last resort). Part 2 = option A (leave the system summary; no code). Finding IDs still to pick. Code for Part 1 needs "approve phase f60-p1".
- 2026-12-08: owner approved phase f60-p1. Implemented on `docs/f60-decisions`: `TaskService.getIncompleteTasks` (public one-shot read over the existing private one) used by `_handleWidgetIntent` before completing; 3 s guard and "unknown list = no change" kept. `flutter analyze` 0 issues, full `flutter test` 1100 pass. Device checks D1/D2 NOT run (emulator only, needs a build).
