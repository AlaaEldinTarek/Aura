# Fix F47g: too many Firestore reads

- **Status:** The owner approved all decisions and both phases on 2026-12-30 ("I agree to everything"). Implemented on
  `fix/f47g`: 1261 Dart tests pass, analyze 0 issues. Read counts measured on the nova 5T, see
  "Results"; the tables in "Problem" and "Expected result" are the earlier calculation
- **Date:** 2026-12-30
- **Level:** C for the code; this document is level A
- **Source:** findings F47(g); static count in `docs/designs/measure-f47g.md`
- **Code read at:** 8f354d8
- **Edit carefully:** none of the four listed files is changed

## Problem

The project is on the Firebase free plan: 50,000 document reads a day for all users together (Firebase quota page, read
2026-12-30). The Firebase console showed about 5,000 reads on 2026-12-29 with 23 active users, most of them only a few
days old.

The cost per user grows with the length of their prayer history. Above the limit, reads are expected to fail for everyone
until the quota resets (around midnight Pacific time).

## Cause (VERIFIED in code)

`measure-f47g.md` missed one thing: `PrayerTrackingService.getStatistics` also calls `calculateCurrentStreak` (365 days)
and `_calculateBestStreak` (up to 5,000 documents, the whole history). **No code reads either result.**

| Source | What it does |
| --- | --- |
| `checkAndAward` | Runs all checks after every prayer, completed task and Wird move. Calls `getStatistics` twice, then reads the same prayer records up to 8 more times |
| Profile | `_loadProfileStats` is created in `build`, so each rebuild reads everything again |
| Unmarking a prayer | Reads every record that prayer ever had, to find one day |
| Task statistics | Reads up to 100 tasks after every change, although the list is already loaded |
| Windows | Reads the task list (up to 200) every 15 seconds and today's prayers every 30 seconds, also while hidden in the tray |

### Prayer documents read (CALCULATED from the code, not measured)

For a signed-in user who records 5 prayers every day and has not earned `consistency_80`:

| Days of history | One check | 5 checks a day | Users that fill the free quota |
| --- | --- | --- | --- |
| 7 | 460 | 2,300 | 21 |
| 30 | 1,610 | 8,050 | 6 |
| 90 | 3,415 | 17,075 | 2 |
| 365 | 11,665 | 58,325 | less than 1 |

Windows: 240 task polls an hour. With 50 tasks that is 12,000 reads an hour, so about 4 hours of one open or hidden
Windows app use the whole daily quota. Windows and Android share the project.

Guests cost nothing here: they do not use Firestore.

## Design

### P1: prayers and achievements

1. **Remove the unused reads.** `getStatistics` no longer calculates streaks, and `PrayerStatistics` loses the two unused
   fields.
2. **One record store.** `PrayerTrackingService` loads the last 31 days once per app run (at most about 155 documents) and
   keeps them in memory. Recording and unmarking update it. It is loaded again after 6 hours, on a forced refresh and
   when the account changes.
3. **All prayer checks use that one list**, through pure functions that are tested without Firebase.
4. **Longer history only when it can change something:**
   - `prayers_100`, `prayers_500`, `on_time_50`, `first_prayer`: the 365-day list is loaded once per app run while one of
     them is not earned. After they are earned it is never loaded for them.
   - Streak: older days are loaded only while the streak is still unbroken at the start of the list.
5. **Check only what the event can change:** a prayer checks prayer achievements, a task checks task achievements, a Wird
   move checks Wird achievements (local data). Opening Profile checks everything; prayers come from memory.
6. **Dhikr:** today dhikr achievements are awarded only at the next prayer, task, Wird move or Profile visit. They are now
   checked when a dhikr session is saved, until all five are earned. The server counts the sessions, which costs one read.
7. **Earned achievements** are kept in memory. Before a new one is awarded, its own document is read once, so an
   achievement earned on another device is not announced twice. If the server does not answer, the award waits for the
   next check.
8. **Profile** creates its statistics once per visit and again after a prayer changes, not in `build`.
9. **Unmark** reads only the records of that day (at most about 5, plus old duplicates).

Achievement rules, numbers shown on screen, stored data and texts stay the same, except decision 1.

### P2: tasks and Windows

1. Task statistics come from the task list that is already loaded, using the same 100 newest tasks as today. On Android
   the daily summary and the task achievements read the copy the listener keeps on the phone, at no cost. On Windows they
   still read up to 100 tasks after a change, because there is no listener.
2. On Windows, the lists refresh when the window gets focus, after a local change, and every 5 minutes while it is
   visible. Today's prayers also refresh when the Islamic day changes (midnight, Fajr). There is no polling while it is hidden. Adhan and reminders use local timers and are not affected.

### Expected result (CALCULATED)

| User | Today | After P1 |
| --- | --- | --- |
| 30 days of history, 5 prayers, app started 3 times | about 8,050 | about 450 |
| 365 days, totals already earned | about 39,300 | about 465 |
| 365 days, totals not earned (rare: few prayers completed) | about 58,325 | at most about 5,500 |

At about 500 reads per active signed-in user, the free plan would carry very roughly 100 such users a day. Other reads
(task list, month calendar) come on top. **This fix delays the limit; it does not remove it.** Before a wide launch the
owner should plan for the paid plan with a budget alert.

## Decisions (owner, 2026-12-30: all four as recommended)

1. **Two achievements that can never be earned (new finding F79, VERIFIED in code):** `perfect_week` and
   `all_on_time_day` look for a prayer named `Dhuhr`, but the app stores `Zuhr`. Fix it in P1? (recommended: yes. Some
   users will then receive them, if their last 7 days or today qualify.)
2. **Changes made on another phone** to older days may reach the achievement checks and the Profile numbers up to 6 hours
   later, or after a restart. Today's prayers still sync at once on Android. Acceptable? (recommended: yes)
3. **Windows refresh:** every 5 minutes while visible and none while hidden? (recommended: yes)
4. **Release:** P1 as 1.2.3+64 on closed testing after 63 is published and before the production application, so the testers
   run the new code? (recommended: yes. P2 can go in the same version.)

## Files

P1:
- `lib/core/services/prayer_tracking_service.dart`, `lib/core/models/prayer_record.dart`
- `lib/core/services/prayer_record_store.dart` (new): the list in memory
- `lib/core/utils/prayer_achievement_rules.dart` (new): the pure rules
- `lib/core/services/achievement_service.dart`: checks per event, earned ids in memory
- `lib/core/services/dhikr_service.dart`, `task_service.dart`, `wird_marker_service.dart`: pass the event
- `lib/core/services/logout_cleanup.dart` and `lib/features/profile/delete_account_dialog.dart`: clear the lists
- `lib/features/profile/profile_stats.dart` (new) and `profile_screen.dart`

P2:
- `lib/core/utils/desktop_refresh.dart` (new), `lib/core/providers/task_provider.dart`,
  `lib/core/services/task_service.dart`
- `lib/features/main/main_wrapper_screen.dart` (the Windows timer)

The debug counter (`FirestoreReadLog`) stays until the real numbers are measured, then it is removed. `measure-f47g.md`,
findings and the folder READMEs are updated.

Contracts: no change to prefs keys, Firestore paths or fields, notification IDs, channels or MethodChannels. No Kotlin
change, no new Firestore index and no rules change.

## Tests (written first)

| Test | Expected |
| --- | --- |
| T1 | Each prayer achievement: earned exactly at its limit, not one below, and the same results as the old rules on 300 random histories |
| T2 | Streak across the 31-day edge: 30, 31, 32, 100 and 366 days give the same result as today |
| T3 | Two or more checks in one run load the records once |
| T4 | Recording and unmarking change the list without a new read |
| T5 | With the total achievements earned, the 365-day list is not loaded |
| T6 | A task event reads no prayers; a Wird event reads nothing from Firestore |
| T7 | Changing the account, logging out or deleting it clears the lists; user B never sees user A's data |
| T8 | An achievement already earned on another device is not awarded or announced again |
| T9 | A failed load is not kept as "no prayers": the next check tries again |
| T10 | Rebuilding Profile does not load the statistics again |
| T11 | F79: `Zuhr` and old `Dhuhr` records both count |
| T12 | P2: no poll while hidden, one on focus, one after 5 minutes visible |

Then `flutter analyze` with 0 issues and all Dart tests.

## Device checks

| Step | Description |
| --- | --- |
| D1 | Debug build, test account with seeded history (30 and 365 days): count the `[F47g]` lines for one prayer, one task and one Profile visit, **before and after** |
| D2 | Record and unmark a prayer: Home, Profile and the calendar agree |
| D3 | Reach an achievement: one toast, and it is still there after a restart |
| D4 | P2 on Windows: a task changed on the phone appears after focusing the window |
| D5 | Firebase console, a week after the release: reads per active user |

### Results 2026-12-30 (run by Claude over adb, nova 5T, temporary phone user)

Release builds of main (8f354d8) and of this branch (f91c433) with the read log switched on, one test account each, both
seeded with the same 150 prayer records (30 days). Documents read, from the app's own counter:

| Action | Before | After |
| --- | --- | --- |
| First Profile visit | 2,179 | 157 |
| Record Fajr | 1,592 | 0 |
| Record Zuhr | 1,606 | 0 |
| Change Fajr to missed | not measured | 0 |
| Second Profile visit | not measured | 4 |

The counter does not include the live listeners (task list, today's prayers).

| Step | Result |
| --- | --- |
| D1 | PASS for 30 days of prayers. 365 days and completing a task: NOT run |
| D2 | PASS for recording and changing: Home and Profile agree (118 then 119 prayers, streak 1, as seeded). Unmarking and the calendar: NOT run |
| D3 | Three achievements awarded once, the same number as the old build, and still there on the next read. The toast and a restart: NOT run |
| D4 | NOT run (Windows) |
| D5 | Open: Firebase console a week after the release |

## Risks

- **Achievements awarded wrongly or missed.** T1 and T2 compare the new rules with the current ones.
- **One user's data shown to another.** The store is keyed by user id and cleared on logout and deletion (T7).

## Independent review (Codex CLI, read-only, two rounds, 2026-12-30)

12 findings, then 8 on the fixes, checked against the code. Fixed: suppressed retries, results arriving after sign-out, incomplete task lists
used too early, dhikr sessions of other devices, records dated tomorrow, unmark racing with a new mark, statistics hidden
by a failed refresh, the Profile count, and the Windows task and Fajr refresh. In the second round:
a sign-out during a check, a task that cannot be read, and a recurring task whose next copy fails.

Accepted, all as before this change: two devices that reach the same achievement in the same moment may both announce it;
the offline Juz switch can replace the earned date of a Juz achievement; marking a prayer again while its old duplicate is
still being deleted can show it unmarked until the next refresh.

## Rollback

Revert the PR. No stored data changes.

## Not in scope

- Moving to the paid plan and setting a budget alert (owner, Firebase console).
- `dhikr_100` and `dhikr_200` count only the last 30 days; unchanged.
- Keeping the prayer list on the phone between app starts. It would lower the cost further, but needs a new prefs key.
