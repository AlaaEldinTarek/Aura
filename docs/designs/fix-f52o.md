# Fix F52o (rest) — remove dead `PrayerTimesNotifier.updateNextPrayer` and fix three stale Kotlin comments

- **Status:** Option A chosen by the owner 2026-12-06 (decision 1). **P1 approved ("approve phase f52o-p1") and implemented on `fix/f52o`; decision 3 taken as yes.** P2 (Kotlin comments) NOT approved and not written: needs "approve phase f52o-p2", after #191 merges (decision 2). Nothing in this document is an approval of a fix.
- **Date:** 2026-12-06
- **Level:** C for the code (needs this spec approved and one "approve phase <name>" per phase); this document is level A
- **Branch:** `fix/f52o` (to be created from `main`)
- **Platform:** P1 is Dart (all platforms). P2 is Android Kotlin, comments only. No Windows-only code.
- **Source:** `reference/findings.md` F52(o). The other items of F52o are done or stale (PR #188, PR #190, and the dead variable `y`); the leftovers were named "needs its own spec" in `docs/designs/fix-p6-khatma-route.md`.
- **Line references:** `origin/main` 9d5b02e, read 2026-12-06 (the older line numbers in the finding, such as `PrayerAlarmReceiver.kt:587-590`, have drifted; the real places are below)
- **Terminology:** F## = finding. Marks: VERIFIED (searched or read in code), UNVERIFIED, UNKNOWN.
  "Edit carefully" = the project list of files that need an approved spec: `PrayerAlarmReceiver.kt` and the prayer-times provider are on it.

--------------------------------------------------------------------------------

## Problem

Four leftovers of F52o are not fixed.

### 1. Dart `PrayerTimesNotifier.updateNextPrayer` has no caller (VERIFIED)

- Definition: `lib/core/providers/prayer_times_provider.dart:497-~575` (about 80 lines).
- Searching `lib` and `test` for `updateNextPrayer` finds only the definition and calls of a different method, `DesktopTrayService.instance.updateNextPrayer` (`prayer_times_provider.dart:200, :275`, `desktop_tray_service.dart:90`). No caller of the notifier method, in code or in tests (VERIFIED).
- It was replaced by `_quickUpdateNextPrayer()` (`:164`, called at `:157`) and by `loadPrayerTimes`.
- **Checked that nothing unique lives in it:** its last block sends coordinates and calculation method to the foreground service (`latitude: state.location?.latitude`, `:562`). The live path does the same on every `loadPrayerTimes` (`:369-375` passes `latitude`, `longitude`, method and Asr madhab). The dead method also lacks the iqama times the live path sends (`:362-364`). So deleting it removes no behavior that runs today.
- Docs that mention it: `lib/core/providers/README.md:16` and `:51`.

### 2. `AdhanFullScreenActivity.kt:358` comment says the opposite of the code (VERIFIED)

`// Stop Vibrate — turns off vibration then closes`. The click listener (`:361-369`) sends the `DISMISS_SILENT` broadcast, sets `isEnabled = false` and `alpha = 0.5f`, and does not call `finish()`. The screen stays open (the sibling comment on "Keep Vibrate" correctly says "screen stays open").

### 3. `PrayerAlarmReceiver.kt:733-734` comment is stale (VERIFIED)

`// PrayerRescheduleService uses placeholder times, so we rely on Flutter ...`. `PrayerRescheduleService` now reschedules from real times saved by Flutter in `aura_prayer_times` (`PrayerRescheduleService.kt:108-129`, log "from real times" `:147`). The placeholder function that the comment describes is already removed (PR #191 deletes the last dead remains of it; before that it was marked "kept as dead code reference only", `:151`). The code under the comment (`requestFlutterUpdateStatic` after Fajr and Isha) is right and stays: only the reason in the comment is wrong. This is an "edit carefully" file; the change is two comment lines.

### 4. `FocusModeReceiver.kt:16-22` KDoc is stale (VERIFIED)

The KDoc says it "Uses notification with fullScreenIntent (same pattern as Adhan)". `onReceive` for `ACTION_FOCUS_ALARM` (`:107-148`) starts `FocusModeService` and calls `startActivity(FocusModeActivity)` directly; it posts no notification and uses no `fullScreenIntent`. (The last dead notification code in this file is removed by PR #191.)

**User impact:** none at runtime. The comments mislead a reader about the Stop Vibrate button, the reschedule path and the Focus launch path, and the dead method is ~80 lines a reader must rule out.

--------------------------------------------------------------------------------

## Goals

1. `updateNextPrayer` is gone from the notifier and no behavior changes.
2. The three comments describe what the code does.
3. No change to compiled behavior: the Kotlin edits are comment-only.

## Non-goals

- No change to `_quickUpdateNextPrayer`, `loadPrayerTimes`, the 20-minute rule, alarms, notification IDs, channels, prefs keys, intent extras or MethodChannels.
- No change to the code under any of the three comments.
- The dead `ACTION_TASK_DONE` / `ACTION_TASK_NOT_DONE` actions in `FocusModeService` and the stale `TOGGLE_SILENT` manifest filter stay (decided in PR #191).

--------------------------------------------------------------------------------

## Options

### A — Two phases, one branch (recommended)

- **P1 (Dart):** delete `updateNextPrayer` and update the two README lines.
- **P2 (Kotlin comments):** replace the three comments with the text below.

Approved separately, so a problem in the "edit carefully" Kotlin file cannot hold up the Dart deletion.

### B — P1 only

Remove the dead method; leave the three Kotlin comments.

### C — Leave as is

No risk, but the misleading comments and the dead method stay.

## Proposed comment text (P2)

`AdhanFullScreenActivity.kt:358`:
`// Stop Vibrate — sends DISMISS_SILENT, then disables the button; the screen stays open`

`PrayerAlarmReceiver.kt:733-734`:
```
// After Fajr or Isha, ask Flutter to recalculate prayer times for the new day.
// PrayerRescheduleService only re-arms alarms from the times Flutter last saved,
// so fresh times for a new day come from Flutter (which has the Adhan library)
// via requestFlutterUpdate().
```

`FocusModeReceiver.kt:16-22` KDoc:
```
/**
 * BroadcastReceiver for Focus Mode.
 *
 * At the alarm it starts FocusModeService (monitoring and persistence) and
 * launches FocusModeActivity directly with startActivity. It posts no
 * notification and uses no fullScreenIntent.
 */
```

## Open decisions (owner)

1. ~~Option A, B or C?~~ **Decided 2026-12-06: Option A** (two phases, one branch). B and C are out of scope.
2. **Order against PR #191:** #191 also edits `FocusModeReceiver.kt` (imports, a dead `when` branch) and `PrayerForegroundService.kt`. The KDoc edit is in a different hunk, so it should merge cleanly; to avoid any conflict, start P2 after #191 merges. Recommended: P1 can start now; P2 after #191.
3. **Docs:** may the change update `providers/README.md` and mark F52o fully done in `findings.md` and `work-queue.md` in the same commits? Recommended: yes.

## Files

- P1: `lib/core/providers/prayer_times_provider.dart`, `lib/core/providers/README.md`
- P2: `android/app/src/main/kotlin/com/aura/hala/AdhanFullScreenActivity.kt`, `PrayerAlarmReceiver.kt`, `FocusModeReceiver.kt` (comments only)
- Docs: `.project-docs/reference/findings.md` (F52o), `.project-docs/work-queue.md`

## Contract check

| Contract | Verdict |
| --- | --- |
| Prefs keys, notification IDs and channels, intent extras, MethodChannels, Firestore paths | Not touched |
| Log tags | Not touched |
| `BackgroundServiceManager.updatePrayerTimes` payload | Unchanged: the live path (`:369`) keeps sending it; only the dead second caller (`:552`) goes |
| "Edit carefully" files | `prayer_times_provider.dart` (P1, delete a dead method) and `PrayerAlarmReceiver.kt` (P2, two comment lines); both need this spec approved |

## Risks

- **P1, low:** a caller by name that a text search cannot see (a dynamic call). Dart has none for a notifier method; `flutter analyze` fails on any missed static caller. Source-text tests that read this file (`f52d_source_test.dart`, `f52jkm_source_test.dart`, `f20c_f52e_source_test.dart`) pin other strings (`_dayTransitionPending`, `rescheduleAfterWake`, the 4001 cancel) and none of them mentions `updateNextPrayer` or the text inside it (VERIFIED by reading their `contains` lines).
- **P2, very low:** comment-only. The one risk is a Kotlin source-text test that reads these comments; none mentions "turns off vibration", "placeholder times" or "same pattern as Adhan" (VERIFIED by search of `android/app/src/test` and `test/`).

## Tests

- P1: `flutter analyze` 0 issues; full `flutter test` unchanged except nothing new fails; T1 (source-text, new): `prayer_times_provider.dart` does not contain `Future<void> updateNextPrayer()` and still contains `_quickUpdateNextPrayer` and the `latitude: locationData.latitude` send in `loadPrayerTimes`.
- P2: Kotlin unit tests (`:app:testDebugUnitTest`) pass; the diff of each Kotlin file shows comment lines only (check with `git diff` before committing).

## Device check

No runtime behavior changes, so no device check applies. A normal install should still show next-prayer updates in the app, the widget and the notification (covered by the existing prayer-time checks).

## Review log

- 2026-12-06: drafted from reading the four places on `main` 9d5b02e. Not reviewed (no EGM review, no second reader). All three owner decisions open.
- 2026-12-06: owner chose Option A (decision 1). Decisions 2 and 3 open. Waiting for "approve phase f52o-p1" (and later "approve phase f52o-p2").
- 2026-12-06: owner approved phase f52o-p1. Implemented on `fix/f52o`: `updateNextPrayer` removed, providers README updated, `test/core/providers/f52o_source_test.dart` added. P2 pending.
- 2026-12-07: owner approved phase f52o-p2 after #191 merged. Three comments replaced on `fix/f52o-p2` (comments only; Kotlin tests 229 run, only the existing `AzkarCardTest` failure).
