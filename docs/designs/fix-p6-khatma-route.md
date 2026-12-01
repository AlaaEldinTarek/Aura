# Fix P6 unused `/khatma_dua` route and a stale comment — F52o (part)

- **Status:** Decision made 2026-12-01 (remove the route) — awaiting "approve phase p6-khatma-route".
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and "approve phase p6-khatma-route"); this document is level A
- **Branch:** `fix/p6-khatma-route` (to be created from `main`)
- **Platform:** Dart only, all platforms. No Kotlin change.
- **Source:** `reference/findings.md` F52(o), the items left open by `docs/designs/fix-p6-android-dead.md`
- **Line references:** `origin/main` 9dbabc3, searched 2026-12-01
- **Terminology:** F## = finding. Marks: VERIFIED (searched in code), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## What is in scope

### 1. The named route `/khatma_dua` (VERIFIED)

- `lib/main.dart:570-574` registers `case '/khatma_dua'` returning `KhatmaDuaScreen`, and `main.dart:56` imports the
  screen. `KhatmaDuaScreen` is used nowhere else in `main.dart`.
- Nothing pushes that name: the string `khatma_dua` appears in `lib/`, `test/` and `android/` only in `main.dart` (the
  route), in `khatma_dua_screen.dart` (translation keys) and in the file/class names.
- The screen is still reached: `khatma_celebration_screen.dart:224` opens it with a direct
  `MaterialPageRoute(builder: (_) => const KhatmaDuaScreen())`. That path does not use the named route, so removing the
  case changes nothing the user can reach.
- Dynamic route names were checked: the `pushReplacementNamed(route)` calls in login and signup take their route from the
  start-route helper (fixed names), and no native code sends route names for this screen.

### 2. Stale comment in `task_provider.dart` (VERIFIED)

- `lib/core/providers/task_provider.dart:23-24` says "Tasks list provider with real-time updates / Uses autoDispose to
  free memory when not in use", but `tasksProvider` is a plain `StreamProvider.family` (`:25`), not `autoDispose`. The
  other providers in the file (`:43` onward) are `autoDispose`; this one is not.
- Fix the comment only. Making the provider `autoDispose` would change when its stream is disposed, which is a behavior
  change and is not in scope.

## Out of scope (and why)

- **The dead variable `y` in `WirdService.undoComplete`** (F52o): already gone. The only `y` in `wird_service.dart` is a
  used local at `:694-695`. The finding is stale; it is marked so in `findings.md`, no code change.
- **`PrayerTimesNotifier.updateNextPrayer`** (`prayer_times_provider.dart:491`, no caller): an "edit carefully" file.
- **The three Kotlin comment fixes** (`AdhanFullScreenActivity.kt:300`, `PrayerAlarmReceiver.kt:587-590`,
  `FocusModeReceiver` KDoc): `PrayerAlarmReceiver.kt` is an "edit carefully" file and the others sit in notification code;
  they need their own spec.
- The `KhatmaDuaScreen` file itself stays (it is used).

## Plan

One commit per item (two commits), analyzer and tests after each.

1. **Route:** in `lib/main.dart` remove the import (`:56`) and the `case '/khatma_dua'` block (`:570-574`). Docs (level A,
   same commit): `.project-docs/reference/architecture.md:40` (route list), `lib/features/main/README.md:32` (route list),
   `lib/features/quran/README.md:25` (drop "route `/khatma_dua`, also"), `.project-docs/modules/quran-wird.md:48`
   (reword: the screen is reached only through the celebration screen's `MaterialPageRoute`).
2. **Comment:** in `task_provider.dart` replace the two comment lines above `tasksProvider` with an accurate one, for
   example `/// Tasks list provider with real-time updates, one stream per filter (not autoDispose).`

On the docs branch afterwards (not in this PR): `findings.md` F52o marks the `/khatma_dua` and `y` items, and
`work-queue.md`.

Not changed: any behavior, prefs keys, strings, Kotlin, the other routes, `KhatmaDuaScreen`.

## Tests and verification

- **T1:** `flutter analyze` 0 errors and no more issues than before (baseline 414 on `main`).
- **T2:** full `flutter test` passes. No new test: nothing reachable changes.
- No build is required beyond the analyzer: both edits are Dart-only and compile-checked by `analyze`. The Android
  and Windows builds are not part of this spec.

## Device check

None needed. Optional (owner): finish a khatma and press the du'a button; the du'a screen still opens. NOT RUN.

## Risk

Very low. The only way this changes behavior is if something pushes `'/khatma_dua'` by name that a search cannot see
(for example a route string built at run time); none was found, and the screen stays reachable through the direct route.

## Decision for the owner

1. **Remove the named route** (it is unused and the screen has a working direct path) or keep it as a future deep-link
   entry point? Keeping it means only the comment fix is done. **Answered 2026-12-01: remove it.**
