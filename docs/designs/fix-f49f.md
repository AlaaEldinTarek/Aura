# Fix F49f — duplicate Asr madhab and calculation method enums

- **Status:** Option A chosen by the owner 2026-12-06 (decision 1). **P1 approved ("approve phase f49f-p1") and implemented on `fix/f49f`; decisions 2 and 3 taken as yes.** P2 (method fold) NOT approved and not written: needs "approve phase f49f-p2", after P1 is merged. NOT yet device-checked (D1-D4). Nothing in this document is an approval of a fix.
- **Date:** 2026-12-06
- **Level:** C for the code (needs this spec approved and one "approve phase <name>" per phase); this document is level A
- **Branch:** `fix/f49f` (to be created from `main`)
- **Platform:** Dart only, all platforms. No Kotlin change (the native contract stays byte for byte).
- **Source:** `reference/findings.md` F49(f) "Duplicate `AsrMadhab` enums ... and two method enums", tag P3 structural cleanup. The bug it caused (F36a) was fixed by FX-0 through the mapping helpers; this spec is only the structural cleanup that finding left open.
- **Line references:** `origin/main` e921eb3, read 2026-12-06
- **Terminology:** F## = finding. Marks: VERIFIED (read or searched in code), UNVERIFIED, UNKNOWN. "Stored value" = the string kept in SharedPreferences. "Core" = `lib/core/models/prayer_settings.dart`. "UI enums" = the two enums under `lib/features/settings/`.

--------------------------------------------------------------------------------

## Problem

Two concepts each have two enums (VERIFIED by search of `lib` and `test`).

| Concept | Core enum (`prayer_settings.dart`) | UI enum (`features/settings/`) |
| --- | --- | --- |
| Asr madhab | `AsrMadhab { shafi, hanafi }` (`:97`), pref form `.name` ('shafi') | `AsrMadhab { shafi('Shafi'), hanafi('Hanafi') }` with EN/AR names and descriptions (`asr_madhab_selection.dart:3`), pref form `.value` |
| Calculation method | `CalculationMethod` (14 values, `:2`), pref form `.name` ('makkah') | `AdhanCalculationMethod` (12 values, `adhan_calculation_method.dart:3`), pref form `.value` ('UmmAlQura') |

**What connects them today:** the UI writes its string form to prefs (`calculation_method`, `asr_madhab`, keys `AppConstants.keyCalculationMethod` / `keyAsrMadhab`). `prayer_times_provider.dart` reads the string back through the mapping helpers `calculationMethodFromPref` and `asrMadhabFromPref` (`prayer_settings.dart`), which accept both forms. Native receives the core enum **name** (contract `prayer_calc_method` / `prayer_asr_madhab`, `prefs-keys.md:52-54`).

**Why it is still worth cleaning up:**

1. **Two types named `AsrMadhab` in one codebase.** A file that imports both fails to compile with an ambiguity error, and an `import ... hide` or alias is the only way out. Today no file imports both (`prayer_screen.dart` and `settings_screen.dart` import only the UI one; the provider, the service and `prayer_refresh.dart` import only the core one: VERIFIED), so the clash is latent, not live.
2. **The mapping is a hand-written second source of truth.** `calculationMethodFromPref` is a 12-case `switch` that must stay in step with the 12 `value:` strings in `AdhanCalculationMethod`. A new method must be added in three places (core enum, UI enum, mapping) plus `_mapToAdhanCalculationMethod` in `prayer_times_service.dart`.
3. **Dead code that wrote the wrong form (VERIFIED):**
   - `PrayerTimesNotifier.setCalculationMethod` and `setAsrMadhab` (`prayer_times_provider.dart:512`, `:520`) have no caller in `lib`, `test` or `android` (searched). They save `method.name` ('makkah'), a different form from the one the UI saves ('UmmAlQura'). The mapping helpers tolerate both today, but this is the mechanism of the original bug (F36a) waiting for a caller.
   - The extensions `CalculationMethodExtension` and `AsrMadhabExtension` on the core enums (`displayName`, `displayNameAr`, `prayer_settings.dart:106`, `:175`) have no caller (searched for `displayName` and the extension names in `lib` and `test`: only the definitions). The UI shows the UI enums' names instead.
4. **Two of the 14 core methods are not reachable from the UI** (`fixedAngle`, `proportional`: the UI enum has 12 values). The service already maps them to Egyptian and MWL (`prayer_times_service.dart:264-269`) and the finding F52p records it. Not a bug; it is why the UI list is shorter.

**User impact today: none.** The bug these caused is already fixed and covered by `prayer_calculation_test.dart`. This is maintainability: one place to add a method, no ambiguous type name, no dead setters that write the wrong form.

## What must not change (the contract this cleanup must keep)

- The **stored values** on devices that already exist: `calculation_method` in {'MuslimWorldLeague', 'Egyptian', 'Karachi', 'UmmAlQura', 'Dubai', 'MoonsightingCommittee', 'NorthAmerica', 'Kuwait', 'Qatar', 'Singapore', 'Tehran', 'Turkey'} and `asr_madhab` in {'Shafi', 'Hanafi'} (the 12 and 2 `value:` strings VERIFIED in the UI enums). A user who set a method before the update must get the same method after it.
- The **native values**: `prayer_calc_method` = `CalculationMethod.name`, `prayer_asr_madhab` = `AsrMadhab.name`.
- Every **English and Arabic string** the pickers show (names and descriptions), exactly.
- The behavior of `calculationMethodFromPref` / `asrMadhabFromPref` for every input they accept today (including the lower-case enum names and the fallback to MWL / Shafi).

--------------------------------------------------------------------------------

## Goals

1. One `AsrMadhab` type and one calculation-method type in the app (UI and core).
2. Adding a method means editing one enum, not three places.
3. The dead setters and unused display extensions are gone.
4. No change in any stored value, native value or shown string.

## Non-goals

- No change to the 12-method picker, the dialogs (F57), the 20-minute rule or prayer-time results.
- No removal of `fixedAngle` / `proportional` from the core enum (the native calculator and F52p reference them).
- No Kotlin change.

--------------------------------------------------------------------------------

## Options

### A — Fold the UI data into the core enums, delete the UI enums (full cleanup)

Move `value`, `nameEn`, `nameAr`, `description`, `descriptionAr`, `getLocalizedName` and `fromValue` onto `CalculationMethod` and `AsrMadhab` in `prayer_settings.dart`; add a `uiMethods` list (the 12 shown in the picker); make `calculationMethodFromPref` / `asrMadhabFromPref` use the same table instead of the hand-written switch; point `prayer_screen.dart`, `settings_screen.dart` and the two dialogs at the core types; delete `asr_madhab_selection.dart` and `adhan_calculation_method.dart`; remove the dead setters and extensions.

- Result: one type per concept; one table to edit.
- Cost: medium. About 7 `lib` files and the 3 tests that name the types, plus README and contract text.
- Risk: the stored strings and the EN/AR strings must move unchanged. Mitigation: a characterization test written first (see Tests) that pins every stored value and every string, and passes before and after.

### B — Madhab only (remove the type-name clash, keep the method split)

Do A for `AsrMadhab` only (the real name clash). Leave `AdhanCalculationMethod` as the picker's presentation type, documented as the UI side of `CalculationMethod`. Remove the dead setters and extensions.

- Result: no ambiguous type name; the method mapping switch stays as today.
- Cost: small (about 5 files).
- Leaves item 2 above (three places to edit for a new method) in place.

### C — Leave as is

The duplicates stay; the dead setters stay. No risk, but a future caller of `setCalculationMethod` would write the wrong form, and a file that imports both `AsrMadhab` types will not compile.

## Phases (if A or B)

- **P1:** the characterization test first (stored values, native names, EN/AR strings, mapping inputs), run green on `main` unchanged; then the madhab fold and the dead setters / extensions removal.
- **P2 (option A only):** the method fold and removal of `AdhanCalculationMethod`.

Approved separately so a problem in the method fold cannot hold up the madhab fix.

## Open decisions (owner)

1. ~~Option A, B or C?~~ **Decided 2026-12-06: Option A** (full fold; P1 madhab and dead code, then P2 method, approved one after the other; P1 is a safe stopping point). B and C are out of scope.
2. **Dead code in P1:** may P1 also remove `setCalculationMethod`, `setAsrMadhab` and the two `displayName` extensions, which have no callers? Recommended: yes (one provider README line changes too).
3. **Device check:** the change is Dart-only but touches the prayer settings screens. Is one phone pass (change method and madhab, restart, times unchanged) enough? Recommended: yes.

## Files (Option A, estimate)

- `lib/core/models/prayer_settings.dart` (fold in, table-driven mapping, remove extensions)
- `lib/features/settings/asr_madhab_selection.dart`, `adhan_calculation_method.dart` (deleted)
- `lib/features/settings/asr_madhab_dialog.dart`, `calculation_method_dialog.dart`, `settings_screen.dart`, `lib/features/prayer/prayer_screen.dart` (imports and type names)
- `lib/core/providers/prayer_times_provider.dart` (remove two dead setters), `lib/core/providers/README.md`
- Tests: `test/core/models/prayer_settings_pref_test.dart` (new characterization test); `prayer_calculation_test.dart`, `prayer_refresh_test.dart`, `prayer_choice_dialogs_test.dart` updated only where they name a removed type
- Docs: `lib/features/settings/README.md`, `lib/core/models/README.md`, `.project-docs/reference/findings.md` (F49f), `.project-docs/work-queue.md`, `contracts/prefs-keys.md` only if wording changes (values do not)

## Contract check

| Contract | Verdict |
| --- | --- |
| Prefs `calculation_method`, `asr_madhab` (stored values) | Unchanged: same 12 and 2 strings, pinned by the new test |
| Native `prayer_calc_method`, `prayer_asr_madhab` (`.name`) | Unchanged |
| MethodChannel payload keys | Not touched |
| Notification IDs, channels, Firestore paths | Not touched |
| Strings (EN/AR names and descriptions) | Moved, not edited; pinned by the test |

## Risks

- **Stored-value drift** (high impact, low likelihood): a typo in a moved string would silently change a user's method on next load (the mapping falls back to MWL). The characterization test, run before and after, is the guard; this is why P1 starts with the test.
- **Ambiguous imports** during the move: caught by `flutter analyze`.
- **Hidden callers by string:** none found; the pref keys are read through `AppConstants`.
- **Arabic digits / RTL:** untouched (no new UI).

## Tests

- T1 (characterization, written first, green before and after): for each of the 12 UI methods, the stored value maps to the expected core method and back (`value` round trip); for 'Shafi' / 'Hanafi' likewise; `.name` forms still map (`'makkah'`, `'hanafi'`); null and unknown fall back to MWL / Shafi.
- T2 (strings): every `nameEn`, `nameAr`, `description`, `descriptionAr` of the 12 methods and 2 madhabs equals a literal snapshot copied from `main` before the move.
- T3 (source-text): `lib/` contains one `enum AsrMadhab` and no `enum AdhanCalculationMethod` (option A); no `setCalculationMethod` / `setAsrMadhab` (decision 2).
- Existing: `prayer_calculation_test.dart` (parity fixture), `prayer_refresh_test.dart`, `prayer_choice_dialogs_test.dart` must pass, edited only where they name a removed type.
- Full `flutter test` and `flutter analyze`: 0 errors, no new issues.

## Device check

| Step | Description |
| --- | --- |
| D1 | On a phone that already has a saved non-default method (for example UmmAlQura) and Hanafi: install the update; the prayer settings show the same method and madhab, prayer times are unchanged |
| D2 | Change method and madhab in Settings and in the prayer page; times update; restart the app; the choice is kept |
| D3 | The same in Arabic: names and descriptions read as before |
| D4 | The persistent notification and the next adhan time match the in-app time after a change (native received the same names) |

## Review log

- 2026-12-06: drafted from reading `prayer_settings.dart`, the two UI enum files, the provider, `prayer_times_service.dart`, `prayer_screen.dart`, `settings_screen.dart`, the dialogs, the contract and the tests. Not reviewed by a second reader. All three owner decisions open.
- 2026-12-06: owner chose Option A (decision 1). Decisions 2 and 3 open. Waiting for "approve phase f49f-p1" (and later "approve phase f49f-p2").
- 2026-12-06: owner approved phase f49f-p1. Implemented on `fix/f49f`: characterization test `test/core/models/prayer_settings_pref_test.dart` written first and green on unchanged `main`; the UI `AsrMadhab` folded into `prayer_settings.dart`; `asr_madhab_selection.dart`, `setCalculationMethod`, `setAsrMadhab`, `AsrMadhabExtension` and `CalculationMethodExtension` removed; imports in the dialog, `settings_screen.dart` and `prayer_screen.dart` updated; READMEs updated. `flutter analyze` clean, full `flutter test` 1095 pass. P2 pending.
- 2026-12-08: P1 merged earlier (PR #201). Owner approved phase f49f-p2. Implemented on `fix/f49f-p2`: the 12 picker strings moved onto `CalculationMethod` (`value`, `nameEn`, `nameAr`, `description`, `descriptionAr`, `uiMethods`, `fromValue`), `calculationMethodFromPref` reads that table, `adhan_calculation_method.dart` deleted. `fixedAngle` / `proportional` carry their name in every text field (never shown). Characterization test kept green plus T7/T8. `flutter analyze` 0 issues, full `flutter test` 1096 pass. Device checks D1-D4 on the emulator NOT run yet.
- 2026-12-08: P2 merged (PR #212). Device checks D1-D4 run on the Android 14 emulator (debug build of `main`), all PASS within the limits stated in `work-queue.md` (D1 used written prefs, not an older build; D3 checked the method dialog only; D4 did not compare the notification text). Not run on the nova 5T.
