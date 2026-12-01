# Fix F9 + F23 — remove two dead Dart-only platform channels

- **Status:** Draft 2026-12-01 — awaiting the owner's decision (below), then "approve phase f9-f23".
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and "approve phase f9-f23"); this document is level A
- **Branch:** `fix/f9-f23` (to be created from `main`)
- **Platform:** Dart only (all platforms). No Kotlin change.
- **Source:** `reference/findings.md` F9 and F23 (owner decision: P6 cleanup, not fix track)
- **Line references:** based on `origin/main` 9dbabc3 (searched 2026-12-01)
- **Terminology:** F## = finding. Marks: VERIFIED (searched in code), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## Problem

Two Dart channels have no native handler and no caller. Both only produce `MissingPluginException`s that are caught.

### F9 — `lib/core/services/silent_mode_service.dart` (98 lines)

- Channel `com.aura.hala/silent_mode`; calls `setEnabled`, `setDuration`, `cancelAll`. No Kotlin registers it (searched
  `android/`, VERIFIED).
- **No importer and no use of `SilentModeService`** in `lib/`, `test/` or `android/`; the only mentions are its own file, a
  README line and docs (searched `origin/main`, VERIFIED). Dart imports are static, so no importer means the class is never
  reached.
- The file reads prefs keys `silent_mode_enabled` and `silent_mode_duration`. Deleting the file does not rename or remove
  any key: the settings code (`AppConstants.keySilentModeEnabled`/`keySilentModeDuration`, `shared_preferences_service.dart`)
  writes them and Kotlin reads them through `FlutterPrefs` (`PrayerAlarmReceiver.kt`, `ToggleSilentModeReceiver.kt`).

### F23 — `HapticFeedback.notify()` and `_channel` in `lib/core/utils/haptic_feedback.dart`

- `notify()` (`:90-92`) invokes `vibrate` on `MethodChannel('flutter/vibration')`, which is not a Flutter engine channel
  and has no handler in `android/`; it is a no-op.
- **No caller of `notify()`** in `lib/` or `test/` (searched `HapticFeedback.notify` and `.notify()`, VERIFIED). `_channel`
  is used only by `notify()` (`:14`, `:92`, VERIFIED).
- After removal, the unprefixed `import 'package:flutter/services.dart';` (`:1`) is unused; the aliased import
  (`flutter.HapticFeedback`) stays.

Why remove: dead code and two false rows in the channel contract that suggest native handlers are missing.

## Not run

No build, no app run. "Not found by search" is the evidence here. Dart has no reflection or dynamic imports in this
project, so a static search of `lib/`, `test/` and `android/` is enough for Dart. Both removals are checked again by
`flutter analyze` (an unresolved reference becomes an error).

--------------------------------------------------------------------------------

## Plan

One commit per finding (two commits).

1. **F9:** delete `lib/core/services/silent_mode_service.dart`.
2. **F23:** in `lib/core/utils/haptic_feedback.dart` remove `_channel`, `notify()` with its doc comment, and the unused
   unprefixed `services.dart` import.
3. **Docs (level A, same commits):**
   - `lib/core/services/README.md:36`: remove the `silent_mode_service.dart` row.
   - `.project-docs/contracts/method-channels.md:17, :18, :41`: remove the three rows, or mark them "removed (F9/F23)".
   - `.project-docs/modules/notifications-native.md:20`: remove the sentence about the missing silent_mode handler.
   - `.project-docs/reference/findings.md` F9 and F23: add "FIXED on `fix/f9-f23`".
   - `.project-docs/work-queue.md`: tick F9 and F23.

Not changed: `preferences_provider.dart` silent mode providers, prefs keys, Kotlin, UI, strings.

## Tests

- **T1:** `flutter analyze` shows no new error or warning (any leftover reference would be an error). Baseline: 414 issues,
  0 errors; expect the count to drop or stay equal.
- **T2:** full `flutter test` still passes. No new test: there is no behavior to assert on code that is removed. A
  source-text test that the files are absent would only restate the deletion.

## Device check

None needed: neither code path ran before (no importer, no caller). A debug run is optional.

## Decisions for the owner

1. **Docs rows in `contracts/method-channels.md`:** remove the three rows (recommended: the contract lists live channels
   only) or keep them marked "removed"?
