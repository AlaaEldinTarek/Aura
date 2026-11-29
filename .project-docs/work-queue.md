# Work Queue — Aura

> Read this file at the start of every session after `/clear`.
> Check off items with `[x]` as they are done.

---

## Phase 1 — PR #140 device checks + merge

- [ ] S-F52d-1 — suppress post-Isha full reload (PR #137)
- [ ] S-F51n-1 — Arabic-Indic digits in iqama countdown
- [ ] S-F51n-2 — Arabic-Indic digits in iqama countdown (run 2)
- [x] S-F52i-1 — Arabic-Indic in azkar counter / progress (PASS nova 5T 2026-11-28)
- [x] S-F51p-1 — monochrome ic_notification in AzkarAlarmReceiver + FocusModeService (PASS nova 5T 2026-11-28)
- [ ] S-F51m-1 — FocusMode restores pre-Focus DND filter + ringer mode
- [x] S-F51m-2 — FocusMode device check run 2 (PASS nova 5T 2026-11-28)
- [x] S-F51m-3 — FocusMode device check run 3 (PASS nova 5T 2026-11-28)
- [x] Merge PR #140 (fix/d3-d4-to-main)

---

## Blocked checks (need live prayer / special conditions)

- [ ] S-F34c-1 — untracked-prayer sheet appears on resume
- [ ] S-F34c-2 — no sheet when all prayers tracked
- [ ] S67 — F34a swipe guard (requires signed-in account)
- [ ] S60 — F51eghkl (requires live prayer timing)
- [ ] S65 — F52bc (requires live prayer notification)

---

## Phase 2 — MEDIUM fixes

- [ ] F51f — adhan beats Focus Mode (pending S28)
- [x] F48a — Qibla accuracy (P1 + P2 vibration merged via PR #142, eb5b789, 2026-11-28; device-checked)
- [ ] F48f — Qibla accuracy part 2 (pending S24)
- [x] F43a — Arabic meaning and source for the daily content: P1 (PR #166, af4b6f9) screen and home card, P2 (PR #167, 635b0bf) widget, 2026-11-29; Arabic wording approved by owner, verses checked against Tafsir Al-Muyassar and four reworded (PR #176), hadith explanations still unverified; device checks passed (owner-observed, APK 1.1.0+60, 2026-11-29); closes F51o item 4c
- [x] F51o — spec merged (PR #147, docs/designs/fix-f51o.md); P1 done (PR #159, 274cc99) P2 done (PR #161, 5dc9e11) and P3 done (PR #163, e30779a), 2026-11-29; item 4c closed by F43a (PRs #166, #167); device checks passed (owner-observed, APK 1.1.0+60, 2026-11-29; empty-task tap, past dot and English dates not named separately)

---

## Phase 3 — P2 fixes

- [ ] F34d — spec merged with F48c (PR #148, docs/designs/fix-f34d-f48c.md); decisions answered 2026-11-28 (no timeout, Arabic text approved); ready for `approve phase P1`
- [ ] F48c — same spec as F34d
- [x] F51r — exact-alarm SecurityException guards at the 7 named sites (PR #157, c7dde61, 2026-11-29); failure path and device check not run; the 5 extra sites were guarded later in PR #170 (a32e183, 2026-11-29); phone check 2026-11-29: test adhan alarm (MainActivity site) fired on time, no errors; real Asr alarm armed the azkar alarm and it fired on time at 14:59 (azkar site VERIFIED); Focus Mode and manual silent-off not exercised; failure path not run

---

## Phase 4 — P3 fixes

- [x] F30f — focus-resume refresh (PR #151, 6ad7e8f, 2026-11-28; device-checked on nova 5T)
- [ ] F47g — Firestore usage (measure first)
- [ ] F49f — duplicate enums: bug fixed by FX-0 (2026-11-08); the duplicates remain, structural cleanup for refactor phase P3 (not a fix)
- [x] F52p — already fixed: both engines map `proportional` to MWL since f9f23ad (2026-11-08); verified in source only

---

## Phase 5 — P6 cleanup (low priority)

- [ ] F9
- [ ] F16 (if S19 passes)
- [ ] F18
- [ ] F23
- [ ] F28
- [ ] F32e
- [ ] F40c
- [ ] F41d
- [ ] F42d
- [ ] F45c
- [ ] F46c
- [ ] F47e
- [ ] F50a
- [ ] F51q
- [ ] F52o

---

## Deferred / follow-ups

- [ ] fix/adhan-stop — keep tray "Stop Adhan" until playback ends + diagnose 30 s timeout
- [ ] Remove tray_quit_log.txt temp file (after owner go-ahead)
- [ ] Play Store upload — one final release after all edits done (new version + build > 60)
- [ ] F55 pin-tasks — parked until feature work starts (branch wip/crazy-haibt-tasks deleted 2026-11-28, last commit e4b1d5c)
