# Fix P6 unused code in screens — F32e, F40c, F41d, F45c, F47e, F50a

- **Status:** Decision made 2026-12-01 (remove consequential leftovers) — awaiting "approve phase p6-unused-screens".
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and "approve phase p6-unused-screens"); this document is level A
- **Branch:** `fix/p6-unused-screens` (to be created from `main`)
- **Platform:** Dart only, all platforms. No Kotlin change.
- **Source:** `reference/findings.md` F32(e), F40(c), F41(d), F45(c), F47(e), F50(a) (all tagged P6 cleanup)
- **Line references:** `origin/main` 9dbabc3, searched 2026-12-01. Several findings give old line numbers; the lines below are
  the current ones.
- **Terminology:** F## = finding. Marks: VERIFIED (searched in code), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## Problem

Six findings list private members that nothing calls. They add noise and, in a few cases, untranslated EN/AR strings that
CLAUDE.md forbids. None is reachable at runtime, so removing them changes no behavior.

## Evidence (VERIFIED by searching `lib/` and `test/` on `origin/main`)

"Not found by search" is not enough alone, so each row also says why a hidden caller is impossible: every member is
private (`_name`, or a top-level `_name`), and Dart privacy is per library, so every possible caller is in the same file,
and all uses in that file were read.

| Finding | File | Members to remove | Uses found |
| --- | --- | --- | --- |
| F32e | `lib/features/home/home_screen.dart` | `_getPrayerEmoji` (`:247`), `_buildDailyProgressRing` (`:1738`), `_buildRecentActivity` (`:1829`), `_getRecentRecords` (`:1927`) | Only the definitions, plus `_getRecentRecords()` called from inside `_buildRecentActivity` (`:1833`), which is itself unused |
| F40c | `lib/features/achievements/achievements_screen.dart` | field `_totalAchievements` (`:24`) and its one assignment (`:43`) | Written, never read |
| F41d | `lib/features/auth/login_screen.dart` | `_isDesktop` (`:13`), `_showDesktopGoogleDialog` (`:95`), `_step` (`:194`) | `_step` is called only inside `_showDesktopGoogleDialog` (`:125-129`); the dialog and `_isDesktop` have no other use |
| F41d | `lib/features/auth/signup_screen.dart` | top-level `_isDesktopSignup` (`:12`) | Only the definition |
| F45c | `lib/features/islamic_events/islamic_events_screen.dart` | local `isDesktop` (`:23`) and the `dart:io` (`:1`) and `kIsWeb` (`:3`) imports | `isDesktop`, `Platform` and `kIsWeb` appear only on those lines |
| F47e | `lib/features/profile/profile_screen.dart` | `_getThemeModeText` (`:587`), `_showThemeDialog` (`:599`), `_showLanguageDialog` (`:1023`), class `_JumuahReminderTile` (`:1162`) | Only the definitions. Settings has its own `_showThemeDialog` and `_showLanguageDialog` (`settings_screen.dart:502, :464`); those are used and stay |
| F50a | `lib/features/splash/splash_screen.dart` | `_requestNotificationPermission` (`:38`) | Only the definition |

Finding F42d (`totalSessions`, 20 uses) and F46c (`ModeSelectionScreen`, still registered as a route in `main.dart:470`)
are NOT in this spec; they need a closer look.

## Plan

One commit per finding (six commits), in this order: F50a, F45c, F40c, F41d, F32e, F47e (smallest first).

For each commit:
1. Delete the listed members. Do not change any other code.
2. Run `flutter analyze`. If removing a member leaves a private helper or an import unused (analyzer `unused_element`,
   `unused_import`, `unused_local_variable`), remove it in the same commit and name it in the commit message (see decision 1).
3. Update the matching folder README (level A, same commit): `lib/features/home/README.md:54`,
   `lib/features/auth/README.md:15, :37`, `lib/features/profile/README.md`, `lib/features/splash/README.md`.

Not changed: prefs keys, notification IDs, strings in `en.json`/`ar.json`, any live Settings code, Kotlin, UI layout.

Docs on the docs branch afterwards (not in this PR): `findings.md` marks F32e, F40c, F41d, F45c, F47e, F50a FIXED;
`work-queue.md` ticks them.

## Tests

- **T1:** `flutter analyze` has 0 errors and no more issues than before (baseline 414 on `main`; expect the count to drop,
  never rise).
- **T2:** full `flutter test` passes. No new test: there is no behavior to assert on removed code.

## Device check

None needed: none of the removed code ran before.

## Risk

Low. A wrong removal would show as an analyzer error (undefined name), not as a runtime change. The one place to read
carefully is `home_screen.dart`, a large file: removing four members must not take a neighbouring method with it, so the
diff is reviewed hunk by hunk.

## Decision for the owner

1. **Consequential removals:** if deleting a member leaves a private helper or import unused, may I remove that too in the
   same commit (the analyzer lists exactly which), or must I stop and ask each time? **Answered 2026-12-01: yes, remove
   them.** Limit: only what the analyzer reports as unused because of the removal; anything else found stays and is
   reported.
