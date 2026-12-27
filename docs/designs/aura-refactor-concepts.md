# Aura refactor: concepts brief (Step 3)

- **Status:** D1 to D6 accepted as proposed by the owner, 2026-12-23 (ADR 0003). Not reviewed by a Goldfish.
- **Author:** Alaa Eldin Tarek (written by Claude) | **Date:** 2026-12-23 | **Code measured:** `main` at ee5d0ca
- **Next:** the Play release (D3) and the master spec `aura-refactor.md` (Step 4). This brief approves no code change.

## 1. Problem

The app works, and the known CRITICAL and HIGH bugs are recorded as fixed. The cost is in changing it: a fix in one
place often needs edits in unrelated files, and much of the behavior can only be checked on a phone.

**Goal:** make the areas that change most safe to change, with no visible difference for the user.

**Non-goals:** new features, UI changes, dependency upgrades, and any change to Firestore data, prefs keys,
notification IDs or channels, alarm request codes, MethodChannel names or log tags.

## 2. What the code looks like today

Counts come from text searches and an import-graph script. They show scale and are not exact audits.

| Finding | Evidence |
| --- | --- |
| Size | 152 Dart files, 51,656 lines; 63 Kotlin files, 13,250 lines |
| Large screens | `tasks_screen` 3,198 lines, `home_screen` 1,958, `task_form_screen` 1,792, `quran_reader_screen` 1,627, `main_wrapper_screen` 1,584, `prayer_screen` 1,511 |
| Large native files | `PrayerAlarmReceiver` 1,135, `PrayerForegroundService` 1,128, `MainActivity` 1,029 |
| **Circular imports in the core** | 12 files form one import cycle: the notification, desktop notification, task, achievement, prayer tracking, prayer alarm, Wird, Wird marker, desktop scheduler and tray services, plus the prayer times and daily status providers |
| Circular imports in screens | 5 files: `main_wrapper`, `quran_screen`, `quran_reader`, `quran_search`, `wird_tab` |
| Singletons | 228 lines use a `Service`, `Manager` or `Handler` `.instance`, in 49 files |
| Direct prefs access | 100 `SharedPreferences.getInstance` lines in 38 files; 30 of the lines are in screens |
| Firestore access | `FirebaseFirestore.instance` is in 8 files, none of them screens |
| Channel access | 12 `MethodChannel(` lines in 8 files; 4 methods are called from two files each, such as `schedulePostPrayerCheck` from both a service and `main_wrapper_screen` |
| Most-changed files since 1 November | `PrayerAlarmReceiver` (24 commits), `MainActivity` (23), `main_wrapper_screen` (22), `PrayerForegroundService` (18), `quran_reader_screen` (16) |
| **Tests tied to source text** | 48 of 142 Dart test files read Dart or Kotlin source files and check their text |
| Automated checks on GitHub | None: there is no `.github` folder |

What is already in good shape: `core` never imports `features`, and screens do not call Firestore directly.

## 3. Where the original plan is weak

The bootstrap plan proposed a feature-first layout, repositories everywhere, and phases P0 to P6. The measurements
argue against parts of it.

1. **The tests would fight the refactor.** Source-text tests fail when correct code moves, and can pass when behavior
   breaks. P0 must sort them before anything moves. The original plan does not mention this.
2. **Moving folders does not fix the main problem.** The 12-file cycle survives any folder layout. A mass move also
   breaks path-based tests, folder READMEs and git blame.
3. **Repositories everywhere is too much.** Firestore is already limited to 8 files. A repository for daily content or
   azkar would add a layer with nothing to protect.
4. **Line count is a poor target.** `task_form_screen` is long but changes less often than `main_wrapper_screen`.
   Order should follow how often a file changes and how risky it is.
5. **A release log policy changes behavior.** The device checks depend on logcat. That belongs outside the refactor.

**Strongest argument against refactoring at all:** the app works, and native regressions show up as a missed adhan.
The answer is to keep each phase useful alone, so work can stop after any phase without leaving a half-done migration.

## 4. Proposed target

- **Folders stay.** New files go beside the code they came from. `dhikl` to `dhikr` is optional, at the very end.
- **One direction for imports:** screens → providers → services → platform and storage access. A test checks it, with
  a list of known exceptions that may only shrink.
- **Replaceable services, no new package.** Services take their dependencies through the constructor, with today's
  objects as defaults. `.instance` stays as a shim until its last caller is gone. Riverpod providers expose the same
  object, so there are never two copies.
- **One Dart file for channel names and one for prefs keys.** Exact strings are pinned by tests against Kotlin.
- **Repositories only where they earn it:** tasks and prayer tracking, which mix guest storage, Firestore and streaks.
- **Screens split by responsibility:** logic moves to a testable class, then widgets move to their own files.
- **Kotlin split by responsibility:** scheduling, silent mode, notification building, and one channel handler per
  channel. Receivers keep their class names, because pending alarms and the manifest refer to them.

## 5. Proposed phases

Each phase needs its own "approve phase PN". Every phase can be shipped and reverted alone.

| Phase | Work | Risk | Useful if we stop here? |
| --- | --- | --- | --- |
| P0 | Sort the source-text tests: keep contract checks, replace behavior checks with real tests, list the rest. Add tests for the areas P2 to P5 touch. Add the import-direction test. | Low | Yes: safer fixes |
| P1 | Channel names and prefs keys in one place each (Dart only) | Low to medium | Yes: fewer contract mistakes |
| P2 | Break the 12-file cycle, one link per PR | Medium to high | Yes: services testable alone |
| P3 | Tasks, then prayer tracking: separate storage from rules (own spec) | High | Yes |
| P4 | Split screens, one per PR: `main_wrapper` → `tasks` → `home` → `prayer` → `quran_reader` → `task_form` | Medium to high | Yes, after each screen |
| P5 | Kotlin: `MainActivity` handlers first, then `PrayerAlarmReceiver`, then `PrayerForegroundService` (own spec) | Very high | Yes, after each file |
| P6 | Leftovers: shims, unused native channels (`ringer_mode`, `app_control`), stricter lints | Low | Finished |

**Checks for every PR:** `flutter analyze` reports 0 issues; all Dart tests pass; Kotlin tests pass when native code or
a contract is touched; the diff has no changed key, ID, channel or tag; the matching device-checklist scenarios are run.

**Rollback:** no phase changes a stored format, so reverting the PR is enough for data. After reverting P2, P3 or P5,
also open the app once and confirm that the alarms are armed and the widgets show data.

## 6. Risks

| Risk | Handling |
| --- | --- |
| Adhan or alarms break silently | P5 comes last, moves one responsibility per PR, and needs a live adhan check on the nova 5T |
| Startup order changes when singletons change | Keep the init order in `main.dart`; add a test for it before P2 |
| Two copies of a service hold different state | Providers return the existing object and never build a second one |
| Windows breaks while Android is checked | Build Windows for P2 and P4, because three desktop services (tray, scheduler, notification) are inside the cycle |
| Old alarms point to moved Kotlin classes | Receiver, service and activity class names do not change |
| Fixes and refactor mix | A bug found during a phase is recorded in `findings.md` and fixed in a separate PR |

## 7. Decisions (all proposals accepted 2026-12-23)

| # | Question | Options | Proposal |
| --- | --- | --- | --- |
| D1 | How deep? | (a) targeted, as in section 4; (b) full feature-first layout with repositories everywhere; (c) stop after P2 | **(a)** |
| D2 | Move folders? | (a) no; (b) yes, in one large step | **(a)** |
| D3 | Release first? | (a) ship the current fixes to Play, then refactor; (b) refactor first and ship once at the end | **(a)**: 1.1.0 was never uploaded, so a later bug report could not be traced to a fix or to the refactor. This reverses the 2026-11-08 choice to upload only after all planned edits. |
| D4 | Native Kotlin? | (a) include P5, decided again after P4; (b) leave Kotlin out | **(a)** |
| D5 | Release logging? | (a) leave as it is; (b) reduce it in a separate, approved change | **(a)** |
| D6 | Checks on GitHub for every PR? | (a) yes, analyze and Dart tests (tooling, needs "approve B"); (b) keep local runs only | **(a)** |

## 8. Unknown or not checked

- Real Firestore read counts (F47g) are not measured. They are needed before P3, so that reads can be compared.
- How many source-text tests can become behavior tests is UNKNOWN until P0 sorts them.
- Emulator scenarios E01 to E04 were recorded as blocked in November, but Android 12, 14 and 16 emulators have been
  used since. Their status needs a fresh look in P0.
- Tests, analyze and builds were not run for this brief.
