# Fix P6 dead screen, dead method and desktop banner stream — F46c, F42d (part), F18

- **Status:** Option B chosen by the owner 2026-12-01 (F46c and F42d part only; F18 deferred) — awaiting "approve phase p6-dead-routes".
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and "approve phase p6-dead-routes"); this document is level A
- **Branch:** `fix/p6-dead-routes` (to be created from `main`)
- **Platform:** Dart only. F46c and F42d are all platforms; F18 is Windows/macOS/Linux desktop code. No Kotlin change.
- **Source:** `reference/findings.md` F46(c), F42(d), F18 (all tagged P6 cleanup; F18 owner decision "dead code")
- **Line references:** `origin/main` 9dbabc3, searched 2026-12-01
- **Terminology:** F## = finding. Marks: VERIFIED (searched in code), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## Problem

Three findings are dead code, but they are not all the same size.

### F46c — `ModeSelectionScreen` and the route `/mode_selection` (VERIFIED, small)

- `lib/features/onboarding/mode_selection_screen.dart` (161 lines): `ModeSelectionScreen` and private `_ModeOption`. Its
  only reference is the route `case '/mode_selection'` in `lib/main.dart:468-472` and the import at `main.dart:30`.
- Nothing pushes `'/mode_selection'` in `lib/`, `test/` or `android/` (searched). The screen uses no `.tr()` keys, so no
  translation key becomes orphaned.
- Routes the app does not know fall to `default:` (`main.dart:575-577`, `SplashScreen`). Since nothing pushes this name,
  removing the case changes no reachable behavior.
- `appModeProvider.setMode` stays: Settings uses it.

### F42d, part — `AzkarNotifier.resetDay` (VERIFIED, tiny)

- `lib/core/providers/azkar_provider.dart:121-124`: `resetDay()` has no caller in `lib/` or `test/`. `AzkarState.empty()`
  stays: the constructor uses it (`:10`).
- **Not in this spec:** `AzkarState.totalSessions`. It is written to and read from the saved Azkar JSON
  (`azkar.dart:252`, `:267`). Removing it changes stored data, which needs its own approved spec.

### F18 — the desktop in-app banner stream (VERIFIED, large: needs a decision)

- `DesktopNotificationService._notifController` (`desktop_notification_service.dart:41`) is never added to (the only
  mentions are `:41-45`), so `notificationStream` never emits and `DesktopInAppNotif` (`:19-30`) is never created.
- The only listener is `main_wrapper_screen.dart:169-177`, which calls `_enqueuePopup`.
- **Consequence found while writing this spec:** `_enqueuePopup` is the only entry to the whole desktop popup system in
  `main_wrapper_screen.dart`: `_popupQueue`, `_activePopup`, `_popupAnimCtrl` (`:80-86`), `_processNextPopup`,
  `_showPopupWindow`, `_dismissCurrentPopup` (`:318-437`), the overlay in `build` (`:1219-~1340`), and the `_NotifPopup` class
  (`:1829`). `_showPopupWindow` shrinks and moves the real app window with `windowManager` (title bar, size, position,
  always-on-top). It is unreachable today, but it is about 300 lines of window code, so removing it is a larger desktop
  change than the finding suggests. Removing only the stream and the subscription would leave all of that orphaned (the
  analyzer would flag `_enqueuePopup`), and the cascade rule in the earlier P6 spec would then pull in the rest.

## Not run

No build, no app run. Evidence is a static search of `lib/`, `test/` and `android/`; `flutter analyze` turns any leftover
reference into an error. For F18 option A the Windows build and one run are also needed (see Device check).

--------------------------------------------------------------------------------

## Plan

One commit per finding (F46c, F42d part, then F18 only if chosen).

1. **F46c:** delete `mode_selection_screen.dart`; in `main.dart` remove the import (`:30`) and the `case '/mode_selection'`
   block (`:468-472`). Docs (level A, same commit): `lib/features/onboarding/README.md` (`:8, :16, :35-36`),
   `.project-docs/modules/settings-prefs.md:27`, `.project-docs/reference/architecture.md:38` (route list).
2. **F42d part:** delete `resetDay()` in `azkar_provider.dart`; update `lib/core/providers/README.md:23`.
3. **F18 (only for option A below):** remove `_notifController`, `notificationStream` and `DesktopInAppNotif` from
   `desktop_notification_service.dart` and fix its class comment; remove the subscription (`:169-177`, field `:77`,
   `cancel` `:296`) and, with it, the popup system listed above (the analyzer reports each member as unused in turn), plus
   any import left unused. Docs: `modules/desktop.md:21`, `lib/core/services/README.md` if it mentions the stream.

Not changed: `totalSessions`, prefs keys, notification IDs, strings, the achievement toast
(`_showAchievementToast`), the tray, adhan and Windows toasts, Kotlin.

## Tests

- **T1:** `flutter analyze` has 0 errors and no more issues than before (baseline 401 on the P6 branch, 414 on `main`).
- **T2:** full `flutter test` passes. No new test: there is no behavior to assert on removed code.

## Device check

- F46c, F42d: none (nothing reached them).
- F18 option A only: **D1 (Windows)**, build and start the app; open Tasks and Prayer, finish a task, and confirm the
  window still behaves normally (title bar, size) and Windows toasts still appear. NOT RUN. Windows build needs
  `C:\aw\nuget` first on PATH and a closed `aura_app.exe`.

## Decision for the owner

1. **F18 scope — answered 2026-12-01: B.** This PR does F46c and F42d part only (two commits, no device check). F18
   stays open and gets its own spec later. Plan step 3 and the F18 device check D1 do not apply to this PR.
   - **A:** remove the stream and the whole unreachable popup system (about 300 lines, Windows build and D1).
   - **B (recommended):** keep F18 out of this PR; this PR does F46c and F42d part only, and F18 gets its own spec and
     phase because it is desktop window code.
   - **C:** leave F18 as it is.
