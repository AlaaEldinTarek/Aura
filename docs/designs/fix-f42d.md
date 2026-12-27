# Fix F42d — remove the unused `AzkarState.totalSessions`

- **Status:** Option A chosen by the owner 2026-12-06 (decision 1). Phase f42d approved by the owner 2026-12-06 ("approve phase f42d"; decisions 2 and 3 taken as yes); implemented on `fix/f42d`. NOT yet device-checked (D1-D4).
- **Date:** 2026-12-06
- **Level:** C for the code (needs this spec approved and "approve phase f42d"); this document is level A
- **Branch:** `fix/f42d` (to be created from `main`)
- **Platform:** Dart only, all platforms. No Kotlin change.
- **Source:** `reference/findings.md` F42(d) (tag P6, dead code); left open by `docs/designs/fix-p6-dead-routes.md`, which removed `resetDay` and said `totalSessions` "changes stored data, which needs its own approved spec"
- **Line references:** `origin/main` 8da3dd5, read 2026-12-06
- **Terminology:** F## = finding. Marks: VERIFIED (searched in code), UNVERIFIED, UNKNOWN.
  `AzkarState.totalSessions` is NOT the same field as `DhikrStats.totalSessions` (see "Do not confuse").

--------------------------------------------------------------------------------

## Problem

`AzkarState.totalSessions` (`lib/core/models/azkar.dart:204`) is a counter that is written and saved but never shown or used.

**Every use of the field (VERIFIED by searching `lib`, `test`, `android` for `totalSessions` on 2026-12-06):**

| Where | What it does |
| --- | --- |
| `azkar.dart:204, :211` | field and required constructor parameter |
| `azkar.dart:235, :242` | `copyWith` parameter |
| `azkar.dart:251` | `toJson`: writes `'totalSessions'` |
| `azkar.dart:266` | `fromJson`: reads `json['totalSessions'] as int? ?? 0` |
| `azkar.dart:277` | `AzkarState.empty()`: `0` |
| `azkar_provider.dart:84` | `_onSessionComplete`: `sessions = state.totalSessions + 1` |
| `azkar_provider.dart:100` | `_onSessionComplete`: writes it back with `copyWith` |
| `azkar_provider.dart:116` | `checkDate`: copies it into the new day's state |

No screen, widget, notification, achievement or test reads it for any other purpose: `azkar_screen.dart` does not mention it, the achievement service uses the Dhikr field (below), and no test under `test/` mentions it (VERIFIED). The Kotlin side does not read `azkar_state` (VERIFIED: no match in `android/`). The `azkar_state` JSON is not synced to Firestore or exported (VERIFIED: the only reader and writer is `azkar_provider.dart`, `prefs.getString` at `:21`, `setString` at `:35`).

**Side effect, already known (finding F42 backlog, now VERIFIED by reading the code):** `_onSessionComplete` adds 1 every time a session goes from incomplete to complete, including after the user un-ticks and re-ticks the last item the same day. The comment at `:87` ("increment sessions if not already done") describes a guard that does not exist: `sessions` is incremented before the `lastDate == today` branch and is always saved. So the number would be wrong even if something displayed it.

**User impact:** none visible. The cost is code and data that look meaningful but are not: one extra key in every saved `azkar_state`, and a wrong counter that a future change could start to display by mistake.

## Do not confuse

`lib/core/models/dhikr.dart:165` has a separate `DhikrStats.totalSessions`, computed from the Dhikr session list (`dhikr_service.dart:136`) and used by the achievements `dhikr_first`, `dhikr_10`, `dhikr_50`, `dhikr_100`, `dhikr_200` (`achievement_service.dart:325-337`) and by `dhikr_stats_screen.dart:133`. It is live and is NOT part of this spec.

--------------------------------------------------------------------------------

## Goals

1. `AzkarState` no longer has `totalSessions`; nothing writes it.
2. Existing users lose nothing they can see: streak, today's ticked items and the streak date are unchanged.
3. An old saved `azkar_state` that still contains `"totalSessions"` loads without error.
4. A user who installs an older app version after this one still loads their state.

## Non-goals

- No change to `streakCount`, `azkar_streak_date`, the day rollover (`checkDate`, F42b) or the stale-streak reset (F42a).
- No change to `DhikrStats.totalSessions` or the Dhikr achievements.
- No new Azkar statistic and no display of a session count (that would be Option B).
- No change to prefs key names, notification IDs, channels, MethodChannels or Firestore paths.

--------------------------------------------------------------------------------

## Options

### A — Remove the field (recommended)

Delete `totalSessions` from the constructor, the field, `copyWith`, `toJson`, `fromJson`, `empty()`, and from the two provider sites (`_onSessionComplete` and `checkDate`). In `_onSessionComplete` the `sessions` local goes away; the streak logic is untouched.

- **Stored data needs no migration.** `fromJson` reads keys by name, so an old JSON that still has `"totalSessions"` is read with the key ignored. The key disappears from storage the next time the state is saved (every toggle, `_save()` at `:33`).
- **Rollback is safe.** An older app version reads a JSON without the key through `?? 0` (`azkar.dart:266`), so it loads with a count of 0; nothing else depends on it.
- The lost counter value is not shown anywhere, so no user sees the change.
- Cost: `azkar.dart` and `azkar_provider.dart`, one new test file, a docs line. Small.

### B — Keep it, fix the counter and show it

Fix the increment (count one session per day per category, not per re-tick) and add a "sessions completed" line to the Azkar screen. This is a new feature: it needs UI, Arabic and English strings (`NumberFormatter` for Arabic digits) and a decision on what counts as a session. Out of scope for a P6 cleanup.

### C — Leave as is

Harmless today. The field stays misleading and keeps the wrong increment.

## Open decisions (owner)

1. ~~Option A, B or C?~~ **Decided 2026-12-06: Option A** (remove the field). B and C are out of scope.
2. **Finding ID / branch name:** keep `F42d` and `fix/f42d`? Recommended: yes.
3. **Docs:** may the same change update the lines that mention the field (`.project-docs/modules/dhikr-azkar.md:17`, `findings.md` F42d and its backlog line, `work-queue.md` F42d, `docs/designs/fix-f42bc.md` is a historical spec and stays as is)? Recommended: yes, except the historical spec.

## Files (Option A)

- `lib/core/models/azkar.dart` (field, constructor, `copyWith`, `toJson`, `fromJson`, `empty`)
- `lib/core/providers/azkar_provider.dart` (`_onSessionComplete`, `checkDate`)
- `test/core/models/azkar_state_test.dart` (new; check the folder first, there is no Azkar model test today)
- Docs: `.project-docs/modules/dhikr-azkar.md`, `.project-docs/reference/findings.md`, `.project-docs/work-queue.md`, `lib/core/models/README.md` only if it lists the field (it does not today; recheck)

## Contract check

| Contract | Verdict |
| --- | --- |
| Prefs keys `azkar_state`, `azkar_streak_date` | Names unchanged. The JSON loses one inner key, `totalSessions`; `prefs-keys.md:94` lists the key as "JSON `AzkarState`" and does not name inner fields, so no contract text changes |
| Native code (Kotlin) | Does not read `azkar_state` (VERIFIED) |
| Firestore, MethodChannels, notification IDs, channels | Not touched |
| Achievements | Use `DhikrStats.totalSessions`, not this field (VERIFIED). Azkar achievements, if any, do not use it |

## Risks

- **Low.** The field has no reader. The one real risk is a hidden reader by dynamic access (`toJson()['totalSessions']`); a text search of `lib`, `test` and `android` found none (VERIFIED), and nothing in `lib` reads the JSON map except `fromJson`.
- A partially removed field would fail to compile (required constructor parameter), so a missed site is caught by `flutter analyze`.

## Tests

- T1 (unit): `AzkarState.fromJson` on a legacy JSON that contains `"totalSessions": 7` returns the same completed sets, `streakCount` and `dateKey` as without the key, and does not throw.
- T2 (unit): `AzkarState.toJson` has no `totalSessions` key and still has the four others.
- T3 (unit): `copyWith(streakCount: 3)` keeps the other fields; `empty()` has streak 0.
- T4 (source-text, same style as `f42bc_source_test.dart`): `azkar_provider.dart` does not contain `totalSessions`; `checkDate` still preserves `streakCount`; `_onSessionComplete` still sets `_kStreakDateKey`.
- Existing: `f42a_source_test.dart` and `f42bc_source_test.dart` must still pass unchanged (VERIFIED: neither mentions the field).
- Full `flutter test` and `flutter analyze`: 0 errors, no new issues.

## Device check

| Step | Description |
| --- | --- |
| D1 | Install over an existing build whose `azkar_state` has a streak and a ticked item (the field is in the stored JSON). Open Azkar: streak and ticked items are as before, no crash |
| D2 | Complete morning Azkar. Streak goes up as before (first completion of the day), the screen shows the completed state |
| D3 | Un-tick and re-tick the last item: no crash, streak does not increase a second time |
| D4 | Force stop and reopen: state is restored |

## Review log

- 2026-12-06: drafted from a read of `azkar.dart`, `azkar_provider.dart` and a search of `lib`, `test`, `android`, `.project-docs`, `docs`. Not reviewed (no EGM review, no second reader). All three owner decisions open.
- 2026-12-06: owner chose Option A (decision 1). Decisions 2 and 3 open. Waiting for the phrase "approve phase f42d".
