# Measure F47g — Firestore reads on the Profile screen and on every achievement check

> **2026-12-30:** the counts below are too low. `getStatistics` also read the whole history for a best streak nobody used.
> Corrected numbers and the fix: `docs/designs/fix-f47g.md`.

- **Status:** Phase f47g-count approved by the owner 2026-12-06 and implemented on `fix/f47g-count` (debug-only read counter, no behavior change; the real numbers still need a debug build run). Static measurement done 2026-12-06 (worst-case document counts from reading the code). **Real counts NOT measured**: they need a signed-in account and either debug counters or the Firebase console. Owner chose the debug counter 2026-12-06 (phase f47g-count, awaiting "approve phase f47g-count"). No code changed. Nothing here is an approval of a fix.
- **Date:** 2026-12-06
- **Level:** A (read-only analysis). Counting code, if wanted, is level C and needs "approve phase f47g-count".
- **Source:** `reference/findings.md` F47(g) "Firestore usage (measure, don't guess)", tag P3.
- **Line references:** `origin/main` 7777abf, read 2026-12-06
- **Terminology:** "read" = one document returned by a Firestore query (the unit Firestore bills). Marks: VERIFIED (read in code), UNVERIFIED (inferred, not run), UNKNOWN.

--------------------------------------------------------------------------------

## Result in one paragraph

The finding named the Profile screen, but the larger cost is `AchievementService.checkAndAward`, which also runs after **every prayer record, every task completion and every Wird marker save**, not only on the Profile screen. For a user with a year of prayer history, one `checkAndAward` can return about 5,000 documents in the worst case (two queries of up to ~1,800 documents each for the 365-day statistics and the streak). The Profile screen adds about 2,000 more on every rebuild. These are upper bounds from the code (VERIFIED by reading); the real numbers for a real account are UNMEASURED.

## What runs, and what each step reads (VERIFIED by reading the code)

Prayer records are one document per prayer per day (deterministic ID since 1.0.0+53, so about 5 per day; older accounts may also hold legacy duplicates, which `getStatistics` still reads and then de-duplicates in memory).

### A. `PrayerTrackingService.getStatistics` (`prayer_tracking_service.dart:300`)

One range query on `users/{uid}/prayer_records` with `.get()` (no source option, so it asks the server). It has **no** guest check (see side findings). Reads = every record in the range: about 5 x days, so up to **~150** for 30 days and up to **~1,825** for 365 days.

### B. `calculateCurrentStreak` (`:449`)

One query for the last 365 days, `Source.serverAndCache` (the default behavior: server when online, cache offline). It reads **every record of the year** to count a streak that is usually under 30 days: up to **~1,825** documents. Guests use local storage (no reads).

### C. Profile screen `_loadProfileStats` (`profile_screen.dart:796`)

`_buildPrayerStatsSummary` creates `FutureBuilder(future: _loadProfileStats())` **inside `build`** (`:589-590`), so each rebuild of the Profile screen runs it again (VERIFIED). One run = 30-day `getStatistics` (A, ~150) + `calculateCurrentStreak` (B, ~1,825) + `getEarnedCount` (reads the whole `achievements` collection, up to ~41 documents, because the app defines 41 achievements). **About 2,000 reads per run, worst case.**

### D. `_AchievementsBadgeGrid` (`profile_screen.dart:1081-1087`)

The future is created once in `initState` (not in `build`), so it runs once per mount, not per rebuild (VERIFIED; this refines the finding). One mount = `checkAndAward` (E) + `getEarnedAchievements` (up to ~41).

### E. `AchievementService.checkAndAward` (`achievement_service.dart:182`)

Returns early for `guest_user` (no reads). For a signed-in user it runs these steps in order; steps marked "if not earned" are skipped once that achievement is earned, so cost falls as the user earns more:

| Step | Reads (worst case) |
| --- | --- |
| earned achievements | up to ~41 |
| `getStatistics` 365 days | up to ~1,825 |
| `calculateCurrentStreak` | up to ~1,825 |
| `perfect_day`: `getMonthData` (if not earned) | up to ~150 |
| `consistency_80`: `getStatistics` 30 days (if not earned) | up to ~150 |
| `perfect_week`: 7-day range (if not earned) | up to ~35 |
| `early_bird`, `night_prayer` (7 days each, if not earned) | up to ~35 each |
| `fajr_streak_30`, `isha_streak_30` (30 days each, if not earned) | up to ~150 each |
| `all_on_time_day`: today (if not earned) | up to ~5 |
| Dhikr `getStatistics`: 30 days of sessions, plus a second query for the newest 365 sessions (streak, `dhikr_service.dart:110-116`) | sessions in 30 days + up to 365 |
| tasks `getStatistics` (`getTasksOnce`, limit 100) | up to 100 |
| each newly earned achievement | 1 write |

**Worst case (user who has earned nothing yet, with a full year of history): about 5,000 reads per call.** A user who has earned the cheap ones still pays the earned-list read and both 365-day queries every time, about 3,700 reads, because those two queries are not conditional (VERIFIED: they run before any `earnedIds` check).

### F. Who calls `checkAndAward` (VERIFIED by search)

| Caller | When |
| --- | --- |
| `prayer_tracking_service.dart:132` | after **every** `recordPrayer` (fire-and-forget) |
| `task_service.dart:540` | after a task is completed |
| `wird_marker_service.dart:106` | after a Wird marker save |
| `profile_screen.dart:1085` | once per Profile mount |

So a user who records 5 prayers a day triggers about 5 checks a day before they ever open Profile.

## Rough daily total (arithmetic on the upper bounds, UNMEASURED)

For one heavy account (a year of data, few achievements earned): 5 prayer checks x ~5,000 = ~25,000, plus 3 task completions x ~5,000 = ~15,000, plus one Profile visit with 3 rebuilds (~5,000 + 3 x ~2,000) = ~11,000. About **50,000 document reads per day for one user**, which equals the Firestore free daily quota for a whole project (50,000 reads a day). This is an upper bound: fewer records, or earned achievements, lower it a lot. It shows the problem is worth measuring, not that it is happening.

## Side findings from this read (all UNVERIFIED at runtime)

1. **`getStatistics` has no guest guard** (`prayer_tracking_service.dart:300`, unlike `getMonthData`, `calculateCurrentStreak` and `recordPrayer`). A guest (`guest_user`) opening Profile runs `_loadProfileStats`, whose `getStatistics` queries `users/guest_user/prayer_records`; the `try/catch` returns zeros on a rules denial. UNVERIFIED whether it costs a failed network call each rebuild. The locked-down Firestore rules (`users/{userId}/**` owner-only) would reject it.
2. **Dhikr achievements use a 30-day window.** `DhikrService.getStatistics` reads sessions from the last 30 days only (`dhikr_service.dart:81-85`) and `totalSessions = sessions.length` (`:136`), but `dhikr_100` and `dhikr_200` read like lifetime counts (`achievement_service.dart:334-337`). UNVERIFIED which the product intends; if lifetime is meant, those two can only be earned by 100 or 200 sessions within 30 days.
3. Firestore offline persistence is not configured in the app (no `persistenceEnabled` or `Settings(` in `lib`), so the platform default applies (on for Android and iOS, off for web). `.get()` still bills a server read each time when online; the cache only helps offline.

## How to get the real numbers (needs the owner or an approved counter)

Option 1 — Firebase console, no code: Firebase console, Firestore, Usage tab, on the `com-aura-hala` project. Use a test account: note the read count, do one prayer record, wait a few minutes, note again (the dashboard lags). Then open Profile once, then pull to rebuild or switch tabs a few times. The difference is the real cost per action. It mixes in other users unless the project is quiet.

Option 2 — a debug read counter (level C, would need "approve phase f47g-count"): a small debug-only counter that logs `docs.length` for each query in `PrayerTrackingService`, `AchievementService`, `DhikrService` and `TaskService`, printed as `[F47g] <query> docs=N`. Read the numbers in logcat on a signed-in debug build for: (a) record one prayer, (b) open Profile, (c) trigger two rebuilds. Not shipped in release. Estimated size: a wrapper and about 10 call sites; no behavior change. This is more precise than the console because it is per action.

Either method gives the table the P3 repository/caching work needs; the findings say to measure before designing it.

## Phase f47g-count (owner chose the debug counter and approved the phase, 2026-12-06; implemented on `fix/f47g-count`)

- **What:** a tiny helper `FirestoreReadLog.note(String label, int docs)` that does `if (kDebugMode) debugPrint('[F47g] $label docs=$docs')`, plus one call after each query in `getStatistics`, `calculateCurrentStreak`, `getMonthData`, `getPrayersForDateRange` (`prayer_tracking_service.dart`), `getEarnedAchievements` and `checkAndAward`'s earned-list read (`achievement_service.dart`), `DhikrService.getStatistics`, and `TaskService.getTasksOnce`. Also one label at the start of `checkAndAward` and `_loadProfileStats` so a log reader can group the lines (`[F47g] --- checkAndAward start`).
- **Release builds:** `kDebugMode` is a compile-time false in release, so nothing is logged or kept; no prefs, channels, IDs, Firestore paths or behavior change.
- **Files:** new `lib/core/utils/firestore_read_log.dart`; the four service files above; `profile_screen.dart` (one start label). A source test pins that the helper is guarded by `kDebugMode`.
- **How you read it:** a debug build on a signed-in account, `adb logcat -s flutter | Select-String F47g`: (a) record one prayer, (b) open Profile, (c) switch tabs and back twice to trigger rebuilds, (d) complete a task. Send me the log and I add the real numbers to this document.
- **After measuring:** remove the counter in the same PR that fixes the cost (or earlier if you want it gone), as decided then.
- **Not included:** any change to the queries themselves; the candidate fixes below stay unapproved.

## Candidate fixes (NOT proposed for approval yet; for after measurement)

- Cache the Profile stats future (create it in `initState` or a provider, refresh on pull) instead of in `build`.
- Make `calculateCurrentStreak` stop at the first gap (query newest first with a limit, or read the 30-day window first) instead of a full year.
- Make `checkAndAward` skip the two 365-day queries when everything they gate is already earned, and derive both from one query.
- Do not run the full achievement check after every prayer; check only the achievements the event can change.
- Add the guest guard to `getStatistics`.

## Not done

- No run on a device, no account, no console access; no numbers other than the code-derived bounds above.
- No code changed. The finding F47g stays open; this document is its static half.

## Review log

- 2026-12-06: static measurement from reading `profile_screen.dart`, `prayer_tracking_service.dart`, `achievement_service.dart`, `dhikr_service.dart`, `task_service.dart`. Not reviewed by a second reader.
- 2026-12-06: owner approved phase f47g-count. Implemented: `lib/core/utils/firestore_read_log.dart` (kDebugMode only), 17 `note` calls in 4 services (labels like `prayer_tracking.getStatistics`, `dhikr.getStatistics(all)`), start markers in `checkAndAward` and `_loadProfileStats`, `test/core/utils/f47g_read_log_test.dart`. Found while adding it: Dhikr `getStatistics` runs two queries (table above updated). Awaiting a debug-build log from the owner.
