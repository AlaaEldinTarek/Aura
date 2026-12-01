# Fix F18 — remove the dead desktop in-app banner stream and the popup system behind it

- **Status:** Decisions made 2026-12-01 (all three as recommended) — awaiting "approve phase f18".
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and "approve phase f18"); this document is level A
- **Branch:** `fix/f18` (to be created from `main`)
- **Platform:** Windows/macOS/Linux desktop code (Dart). The files are compiled on Android too but every use is behind
  `_isDesktop`. No Kotlin change.
- **Source:** `reference/findings.md` F18 (owner decision: dead code, P6); scope option A of
  `docs/designs/fix-p6-dead-routes.md`, deferred on 2026-12-01; open question 4 of
  `docs/designs/desktop-single-adhan-popup.md` ("the unused adhan popup branch")
- **Line references:** `origin/main` 9dbabc3, read 2026-12-01
- **Terminology:** F## = finding, D## = device check. Marks: VERIFIED (read in code or searched), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## Problem

`DesktopNotificationService.notificationStream` never emits, so the desktop popup system in `main_wrapper_screen.dart`
never runs. It is about 300 lines, and part of it moves and resizes the real app window.

### Why nothing reaches the popup (VERIFIED)

- `DesktopNotificationService._notifController` (`desktop_notification_service.dart:41`) is created and exposed as
  `notificationStream` (`:45`). Nothing ever calls `.add` on it (the only mentions of `_notifController` are `:41-45`).
- `DesktopInAppNotif` (`:19-30`) is therefore never constructed; there is no other reference in `lib/` or `test/`.
- The only listener is `main_wrapper_screen.dart:169-177`, which calls `_enqueuePopup`.
- `_enqueuePopup` is the only entry to the popup system. The adhan layout inside it (`_NotifPopup.isAdhan`) was already
  unreachable before (no code created `isAdhan: true`; open question 4 of the single-adhan-popup spec). Today's adhan
  popup is a Windows toast, not this overlay.

### What goes with it (all in `lib/features/main/main_wrapper_screen.dart`, VERIFIED by reading it)

| Part | Lines |
| --- | --- |
| Fields `_desktopNotifSub`, `_activePopup`, `_popupQueue`, `_isShowingPopup`, `_popupDismissing`, `_popupWasVisible`, `_autoDismissTimer`, `_popupAnimCtrl` | `:77-86` |
| Subscription | `:168-178` |
| `dispose()` lines for `_autoDismissTimer`, `_popupAnimCtrl`, `_desktopNotifSub` | `:292, :294, :296` |
| `_enqueuePopup`, `_processNextPopup`, `_showPopupWindow`, `_dismissCurrentPopup` | `:316-442` |
| Overlay in `build` (`popupOverlay`, `Stack`) | `:1217-~1345`, `:1391-1392` |
| Class `_NotifPopup` | `:1828-1847` |
| Imports that become unused: `window_manager`, `window_size.dart`, `desktop_adhan_service.dart`, `aura_button.dart` | `:9, :13, :24, :57` |

`_showPopupWindow` and `_dismissCurrentPopup` call `windowManager` to hide the title bar, set size and position, set
always-on-top and skip-taskbar, then restore size with the F63 work-area rules. None of it runs today.

Not removed, because they have other uses (VERIFIED): `Timer` (`_prayerSyncTimer`), `TickerProviderStateMixin` (the
`TabController`, `:135`), `AppTypography`, `DesktopNotificationService` itself (`isDesktop`,
`showAchievementNotification`), `dart:async`. In `window_size.dart`, `adaptiveWindowSize`, `currentWorkArea` and
`fitMinimumSize` stay: `main.dart:86-87` and `test/core/utils/window_size_test.dart` still use them.

### `recordPrayerOnTime` (decision 2)

`DesktopNotificationService.recordPrayerOnTime` (`:228`) is a public wrapper whose doc comment says it is called from the
popup adhan layout; its only caller is that layout (`main_wrapper_screen.dart:1327`, VERIFIED). After this change it has
no caller. The Windows toast "Prayed ✓" button records through its own path (`_recordPrayerStatus`), which stays.

## Not run

No build and no app run. "Not found by search" alone is not enough, so removal order is checked by `flutter analyze`
(any leftover reference is an error) and the builds below. The Windows window behavior is checked by D1 and D2, which the
owner runs.

--------------------------------------------------------------------------------

## Plan

Two commits.

1. **Popup system:** remove everything in the table above from `main_wrapper_screen.dart`, then the imports the analyzer
   reports as unused because of it. The `build` method returns the shell directly where it returned a `Stack` only
   when the overlay existed. The diff is reviewed hunk by hunk: `main_wrapper_screen.dart` is about 2000 lines.
2. **Stream:** in `desktop_notification_service.dart` remove `_notifController`, `notificationStream`, the class
   `DesktopInAppNotif`, and fix the class doc comment (`:32-36`, which says `MainWrapperScreen` shows banners). If
   decision 2 is "remove", also remove `recordPrayerOnTime`. Remove any import this leaves unused.

Docs (level A, same commits): `lib/features/main/README.md` (`:74, :83, :97` and the popup text),
`.project-docs/modules/desktop.md:21`, `lib/core/services/README.md` if it names the stream.
On the docs branch afterwards, not in this PR: `findings.md` F18 FIXED and the "Popup queue can stall" backlog line
(`findings.md:350`) marked moot; `work-queue.md`.

Not changed: the Windows toasts (adhan, pre-prayer, post-prayer check, tasks, wird, digest), the tray,
`DesktopAdhanService`, the achievement in-app toast (`_showAchievementToast`), startup window sizing in `main.dart`,
`window_size.dart`, prefs keys, notification IDs, strings, Kotlin.

## Amendment 2026-12-01 (found while coding)

`test/features/main/f34e_source_test.dart` (F34e) asserts that `main_wrapper_screen.dart` still contains the popup guard,
`popupOverlay =` and `Stack(children: [shell, popupOverlay])`. This spec did not list it, and it failed once the popup
system was removed. The owner approved deleting it in chat; it is the third commit of the PR (`598f80a`). Also found: the
`window_size.dart` import must stay in `main_wrapper_screen.dart` (the sidebar uses `desktopTextScale`), so only three
imports were removed there, not four.

## Tests and verification

- **T1:** `flutter analyze` has 0 errors and no more issues than before (baseline 414 on `main`; expect it to drop).
- **T2:** full `flutter test` passes. No new test: there is no behavior to assert on removed code.
- **T3 (needs approval, decision 3):** Windows release build and Android debug build. CLAUDE.md and the desktop-edits
  rule require both to confirm nothing platform-specific broke. The Windows build needs `C:\aw\nuget` first on PATH and
  a closed `aura_app.exe`, so I will ask before closing it. Nothing is installed on a phone.

## Device checks (owner, Windows) — NOT RUN

- **D1:** start the app normally: window size, title bar and minimum size look as before; resize it below 800 px and
  back (compact sidebar still works).
- **D2:** start with the exe's `--startup` (hidden, tray only), open the window from the tray, then use the tray Hide and
  Quit items.
- **D3:** a task reminder or Test Notification toast still appears and its buttons work (toasts are untouched, this
  confirms the notification service still loads).

## Risk

Medium for one reason: the removed code manipulates the real window, and a wrong hunk in a 2000-line file could take a
neighbouring method with it. Analyzer errors would show that. Window behavior is unchanged only because the code never
ran; D1 and D2 are the proof on a real window.

## Decisions for the owner (all answered 2026-12-01: accept all three recommendations)

1. **Scope:** do option A (remove the stream and the whole popup system, as listed), as you deferred earlier?
   **Answered: yes.**
2. **`recordPrayerOnTime`:** remove it (no caller left, and its comment names the removed popup) or keep it?
   **Answered: remove it.**
3. **Builds:** may I run the Windows release build (asking before I close a running `aura_app.exe`) and the Android debug
   build as verification? No install on a phone. **Answered: yes.** The permission covers these two builds only; closing
   a running `aura_app.exe` is still asked at that moment.
