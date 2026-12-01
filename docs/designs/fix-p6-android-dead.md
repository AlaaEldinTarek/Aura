# Fix P6 Android dead files and small cleanups — F51q (files), F52o (part)

- **Status:** Decisions made 2026-12-01 (all three as recommended) — awaiting "approve phase p6-android-dead".
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and "approve phase p6-android-dead"); this document is level A
- **Branch:** `fix/p6-android-dead` (to be created from `main`)
- **Platform:** Android native files and manifest; one Dart import. Windows is not touched.
- **Source:** `reference/findings.md` F51(q) and F52(o), both tagged P6 cleanup
- **Line references:** `origin/main` 9dbabc3, searched 2026-12-01
- **Terminology:** F## = finding. Marks: VERIFIED (searched in code), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## Scope

Only **whole unreferenced files** and trivial one-line cleanups. This spec deliberately does NOT touch:

- code inside live Kotlin receivers and services (`PrayerAlarmReceiver`, `FocusModeReceiver`, `FocusModeService`,
  `ToggleSilentModeReceiver`, `PrayerForegroundService`, `AdhanPlayer`, `DailyContentWidget`, …): the other F51q items
  (dead branches, `ACTION_FOCUS_COMPLETE`, channel `focus_mode`, notification 5999, `aura_focus_state`) are contracts or
  "edit carefully" files and need their own spec;
- `PrayerTimesNotifier.updateNextPrayer` (`prayer_times_provider.dart` is an "edit carefully" file);
- the `/khatma_dua` route: F52o says it is never pushed by name, but `main.dart:570` registers it and
  `khatma_celebration_screen.dart:8` imports its screen, so that claim needs a closer look (UNVERIFIED);
- stale comments, and the dead variable `y` in `WirdService.undoComplete`.

## Evidence (VERIFIED by searching `lib/`, `test/` and `android/` on `origin/main`)

| Item | What | Uses found |
| --- | --- | --- |
| `AuraAccessibilityService.kt` (63 lines) | accessibility service | Not in the manifest (`AndroidManifest.xml:352` is a comment saying it was removed). Remaining references: proguard keep `proguard-rules.pro:37`; `res/xml/aura_accessibility_service.xml`, whose only use is the string below; `strings.xml:35-36` `accessibility_service_description`, used only by that xml |
| `WidgetUpdateService.kt` (88 lines) | widget refresh service | Not in the manifest; no other reference in `lib/`, `test/`, `android/` |
| `RingProgressView.kt` (68 lines) | custom `View` | Only its own definition |
| `BackgroundServiceHandler.kt` (75 lines) | duplicate `background_service` handler | Never instantiated; `MainActivity` registers its own handler. Only other mention: the name in the `startService callers are on allowlist` set in `NativePrefsContractTest.kt:54` |
| `AndroidManifest.xml:37` | second `uses-permission INTERNET` | The first is at `:3`; same permission twice |
| `lib/main.dart:23` | `import 'core/services/quran_service.dart'` | `QuranService` / `quran_service` appear nowhere else in `main.dart`; the analyzer already reports it unused |
| Four junk files under `android/app/src/main/res/` | tracked files named like shell commands (three `drawable… && mv C:…widget_*_glass_*.xml`, one `layout… && cp …prayer_notification_small_rtl.xml`), 375–6366 bytes | They are old copies, not the live resources: blob ids differ from the real `drawable/widget_card_glass_ios_dark.xml`, `widget_countdown_glass_dark.xml`, `widget_date_glass_dark.xml`, and `prayer_notification_small_rtl` is referenced nowhere and has no live layout. Their content stays in git history |

"Not found by search" is not enough alone, so also: every Kotlin class above is a top-level class referenced only by name,
and the manifest, proguard file, tests and Dart code were all searched for those names (VERIFIED). Reflection by
string name would not show in a search; none of these names appears as a string literal.

## Plan

Five commits, smallest risk first. After each: update the docs named.

1. **`AuraAccessibilityService`:** delete the `.kt`, `res/xml/aura_accessibility_service.xml`, the string
   (`strings.xml:35-36`) and the proguard keep line (`proguard-rules.pro:37`). Docs: `kotlin/com/aura/hala/README.md:49`,
   `modules/focus-mode.md:14` and `contracts/prefs-keys.md:97` (keep the history sentence, drop the "file exists" wording).
2. **`WidgetUpdateService` and `RingProgressView`:** delete both. Docs: `kotlin README :48, :50`, `modules/widgets.md:7`,
   `modules/notifications-native.md:57-58`, and remove `WidgetUpdateService` from the Kotlin TAG list in
   `contracts/log-tags.md` (a log tag is a contract; it goes in the same commit as the file).
3. **`BackgroundServiceHandler`:** delete the file; remove its name from the allowlist in `NativePrefsContractTest.kt:54`
   (decision 1); remove it from `contracts/log-tags.md` and `kotlin README :47`; `contracts/method-channels.md:11` drop the
   "duplicate handler" note.
4. **Manifest and import:** delete the second `INTERNET` line (`AndroidManifest.xml:37`) and the unused import
   (`main.dart:23`). The effective permission set is unchanged.
5. **Junk files:** `git rm` the four files (their names contain odd characters, so by listing them with
   `git ls-files -z` and a match on `&&`, not by typing the names). Docs: `modules/notifications-native.md:83-84`.

Docs on the docs branch afterwards (not in this PR): `findings.md` F51q (files part) and F52o (part) marked FIXED,
`work-queue.md`.

Not changed: prefs keys, notification IDs, channels, MethodChannel names, Dart behavior, UI, strings in `en.json` /
`ar.json`.

## Tests and verification

- **T1:** `flutter analyze` 0 errors and no more issues than before (the unused-import warning for `quran_service.dart`
  disappears).
- **T2:** full `flutter test` passes.
- **T3 (needs approval to run, decision 3):** Android debug build compiles (`flutter build apk --debug`), so a leftover
  reference to a deleted class or resource would fail here. Proguard rules are not exercised by a debug build, so one
  release build (`flutter build apk --release --obfuscate --split-debug-info=build/debug-info`) is also needed before the
  PR, since commit 1 edits `proguard-rules.pro`.
- **T4 (same approval):** `./gradlew :app:testDebugUnitTest` from `android/` (186 tests on `main` as of 2026-11-29),
  including `NativePrefsContractTest` after the allowlist edit.
- **Merged-manifest check:** after the build, the merged `AndroidManifest.xml` has `INTERNET` once.

Nothing is installed on a phone by this spec.

## Device check

None required for the removals themselves. The release build in T3 is the check that matters for proguard. Optional: if
the owner installs the release APK, open the app and the widgets once. NOT RUN.

## Risk

Low for the Dart import and the manifest line. Medium for the Kotlin and resource deletions only because a hidden
reference (a string-named lookup) would not show up in a search; the build and unit tests in T3 and T4 are what rule that
out, so the PR must not be opened before they pass. Deleting the junk files is reversible from git history.

## Decisions for the owner (all answered 2026-12-01: accept all three recommendations)

1. **`NativePrefsContractTest.kt:54`:** remove the stale `"BackgroundServiceHandler.kt"` entry from the allowlist
   (one string in a test case) or leave it (harmless but stale)? **Answered: remove it.**
2. **Junk files:** delete the four (unreferenced old copies, still in git history) or leave them? **Answered: delete.**
3. **Verification builds:** may I run `flutter build apk --debug`, one release build, and the Kotlin unit tests
   (`./gradlew :app:testDebugUnitTest`) as part of this phase? No install. **Answered: yes.** The permission covers
   these three runs only, not installing on a phone.
