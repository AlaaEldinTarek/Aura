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

- [x] F51f — adhan beats Focus Mode: bug confirmed (S28, 2026-11-29); fix 11090cb on `fix/f51f`, PR #178 MERGED 2026-12-01 (merge 61c58d4); screen behavior VERIFIED after the fix (Zuhr 11:42, Asr 14:43, 2026-11-30); rerun 2026-12-05 with a real Focus session (task F51fTest due 15:28, 25 min) plus the Profile test adhan: nova 5T release 1.1.0+60 (Focus 15:28:00, adhan 15:28:04, `FocusModeService` logged "Adhan/azkar screen visible" and pass-through = true) and emulator-5554 debug (run-as broadcasts, same log lines) both VERIFIED in logcat; adhan player logged NOW PLAYING (audio heard by ear: NOT confirmed). In both runs the adhan screen closed in the same second as a tap on Android's "Screen pinned" dialog OK (phone 15:28:21, emulator 15:10:31), then Focus resumed (pass-through off); whether that tap closed it is UNVERIFIED, and the ✕ button was never tapped during a Focus session (UNVERIFIED), S28b and S44 UNVERIFIED. Side finding: the task form has two durations, "how much time do you need" (`estimatedMinutes`) and the Focus duration (`focusDurationMinutes`, default 25, own chips under the Focus toggle); not a bug, but the two are easy to confuse
- [x] F51s — silent-mode restore leaves the phone silent after Focus Mode: fix e01e352 on `fix/silent-restore`, PR #179 MERGED 2026-12-01; unit-tested; device check D1 PASSED on nova 5T 2026-12-06 (Focus 09:15–09:30 covering a test adhan at 09:15:00; Focus restored ringer to normal at 09:30:00; at 09:35:00 SilentOffReceiver logged "Ringer mode is 2 (not vibrate), restore of 0 skipped"; ringer stayed 2 through 09:40); D2–D5 still NOT run **Device checks 2026-12-07 (nova 5T): D1-D4b PASS (D2 incl. an unplanned real Asr adhan inside the window: "Silent already active", restore moved to window end, ringer back to 2; D3 vibrate-before-adhan stays 1; D4a Stop vibration 1->2; D4b Focus + adhan: "Ringer mode is 2 (not vibrate), restore of 0 skipped"). D5 step 3 FAIL: 60-min Focus, adhan at 2 min, window end wrote ringer 1->0 while Focus still running (restore only checks "still vibrate?", saved mode was 0 under Focus DND); step 4 PASS (Focus end restored ringer 2 / zen 0; Volume Up x3 not tested, injected keys cannot exit). Also seen: Lock Task violation, AdhanFullScreenActivity blocked inside Focus (adhan audible, screen not shown); the Maghrib 17:24 restore was not captured (phone disconnected). **D5 step 3 REPRODUCED on the Android 14 emulator 2026-12-07** (25-min Focus 16:35-17:00; real Fajr adhan at 16:36:00 inside it: "Saved ringer mode: 0"; at the window end 16:56:00 SilentOffReceiver "Restored ringer mode to: 0" and DND switched on while Focus was still running; Focus end 17:00:00 then restored ringer 2 / zen off; 0 FATAL EXCEPTION; Lock Task violation for AzkarFullScreenActivity at 16:52). So it is a code bug in the restore check, not a phone quirk. Separate items to log: D5 step 3, Lock Task vs adhan screen.**
- [x] F51t — task card stays after Done in Focus Mode: fix 4427578 on `fix/focus-done-card`, PR #180 MERGED 2026-12-01; device checks D1–D4 still NOT run; the merged `main` passes the full `flutter test` (1058) and the Kotlin unit tests **Device checks 2026-12-07 on the Android 14 emulator (release 1.1.0+60): D1 PASS (Yes clears card 4181, "User marked task as DONE"), D2 PASS (No then Skip & Close: card stays, task overdue and not completed), D3 PASS (card Done during Focus then Yes: stays completed), D4 PASS (card Done, Tasks-screen Complete, Next Task widget all complete the task and clear the card); no FATAL EXCEPTION. Notes: widget Done logged "streak: task list unavailable, TimeoutException after 3 s, streak unchanged" (not investigated); a task_reminders ranker_group summary record lingers after Done. Not run on the phone.**
- [x] F48a — Qibla accuracy (P1 + P2 vibration merged via PR #142, eb5b789, 2026-11-28; device-checked)
- [ ] F48f — Qibla accuracy part 2 (pending S24)
- [x] F43a — Arabic meaning and source for the daily content: P1 (PR #166, af4b6f9) screen and home card, P2 (PR #167, 635b0bf) widget, 2026-11-29; Arabic wording approved by owner, verses checked against Tafsir Al-Muyassar and four reworded (PR #176), hadith explanations still unverified; device checks passed (owner-observed, APK 1.1.0+60, 2026-11-29); closes F51o item 4c
- [x] F51o — spec merged (PR #147, docs/designs/fix-f51o.md); P1 done (PR #159, 274cc99) P2 done (PR #161, 5dc9e11) and P3 done (PR #163, e30779a), 2026-11-29; item 4c closed by F43a (PRs #166, #167); device checks passed (owner-observed, APK 1.1.0+60, 2026-11-29; empty-task tap, past dot and English dates not named separately)

---

## Phase 3 — P2 fixes

- [x] F34d — fixed with F48c (PR #152, merge d0f0032, 2026-11-28; spec docs/designs/fix-f34d-f48c.md); Windows check S-F34d PASS 2026-11-28 (run by Claude, not owner-observed); Android tab behavior not exercised by hand
- [x] F48c — same PR as F34d; Windows check S-F48c PASS 2026-11-28 (message shown instead of spinner); not run: Android Qibla, the Arabic text on screen, whether Windows still asks for a location
- [x] F51r — exact-alarm SecurityException guards at the 7 named sites (PR #157, c7dde61, 2026-11-29); failure path and device check not run; the 5 extra sites were guarded later in PR #170 (a32e183, 2026-11-29); phone check 2026-11-29: test adhan alarm (MainActivity site) fired on time, no errors; real Asr alarm armed the azkar alarm and it fired on time at 14:59 (azkar site VERIFIED); Focus Mode and manual silent-off not exercised; failure path not run

---

## Phase 4 — P3 fixes

- [x] F30f — focus-resume refresh (PR #151, 6ad7e8f, 2026-11-28; device-checked on nova 5T)
- [ ] F47g — Firestore usage (measure first) — static worst-case measurement done 2026-12-06 (docs/designs/measure-f47g.md: one `checkAndAward` up to ~5,000 reads, also runs after every prayer record, task completion and Wird marker; Profile rebuild up to ~2,000); debug-only read counter (phase f47g-count, owner approved) implemented on `fix/f47g-count`; REAL numbers NOT measured yet: run a debug build on a signed-in account and send the `[F47g]` logcat lines
- [ ] F49f — duplicate enums: bug fixed by FX-0 (2026-11-08); the duplicates remain, structural cleanup for refactor phase P3 (not a fix) **Update 2026-12-08:** P1 merged (PR #201); P2 (method enum fold) implemented on `fix/f49f-p2` (owner approved phase f49f-p2), analyze 0, 1096 tests pass, device checks D1-D4 NOT run. **Update 2026-12-06 (spec docs/designs/fix-f49f.md, Option A):** P1 done on `fix/f49f` (owner approved phase f49f-p1): one `AsrMadhab` type, dead setters and extensions removed, characterization test added; PR not opened yet; device checks D1-D4 NOT run. P2 (method enum fold) still needs "approve phase f49f-p2"
- [x] F52p — already fixed: both engines map `proportional` to MWL since f9f23ad (2026-11-08); verified in source only

---

## Phase 5 — P6 cleanup (low priority)

- [x] F9 — SilentModeService removed: PR #185 MERGED, 2026-12-01; spec docs/designs/fix-f9-f23.md; full `flutter test` 1044 pass, analyze 0 errors; no device check applies
- [ ] F16 (if S19 passes) — blocked on device check S19
- [x] F18 — dead desktop banner stream and the unreachable popup system (about 310 lines of `windowManager` window code) removed: PR #189 MERGED (5a0e291), 2026-12-01; spec docs/designs/fix-f18.md (all three decisions accepted by the owner); also removed `recordPrayerOnTime` and the obsolete `test/features/main/f34e_source_test.dart` (not in the spec; deleted with the owner's go-ahead). Full `flutter test` 1043 pass, analyze 410 issues / 0 errors, Android debug build and Windows release build built (exe not launched); Windows device checks D1–D3 NOT run
- [x] F23 — HapticFeedback.notify and the flutter/vibration channel removed: PR #185 MERGED, 2026-12-01
- [x] F28 — desktopVersion set to 1.0.3.114 plus a drift test against msix_version: PR #184 MERGED, 2026-12-01; spec docs/designs/fix-f28.md; test passes; device check D1 (Windows Settings → About) not run
- [x] F32e — PR #186 MERGED, 2026-12-01; spec docs/designs/fix-p6-unused-screens.md; full `flutter test` 1044 pass, analyze 401 issues / 0 errors
- [x] F40c — PR #186 MERGED (same PR as F32e)
- [x] F41d — PR #186 MERGED (same PR as F32e)
- [x] F42d — `AzkarNotifier.resetDay` removed (PR #187 MERGED, 2026-12-01); `AzkarState.totalSessions` removed 2026-12-06 on `fix/f42d` (Option A, owner approved phase f42d; spec docs/designs/fix-f42d.md; PR not opened yet); `flutter analyze` and full `flutter test` results in the PR; device checks D1-D4 NOT run **Device checks 2026-12-07 on nova 5T (build 1.1.0 vc60, already contains #198): D2 PASS (morning + evening lists complete, streak stays 1), D3 PASS (untick/re-tick last item: no crash, streak stays 1), D4 PASS (force-stop + reopen restores ticks and streak); logcat has 0 FATAL EXCEPTION / FormatException. D1 (load old data) NOT shown: needs an older build installed over real data.**
- [x] F45c — PR #186 MERGED (same PR as F32e)
- [x] F46c — ModeSelectionScreen and the /mode_selection route removed: PR #187 MERGED, 2026-12-01; spec docs/designs/fix-p6-dead-routes.md; full `flutter test` 1044 pass, analyze 413 issues / 0 errors
- [x] F47e — PR #186 MERGED (same PR as F32e)
- [x] F50a — PR #186 MERGED (same PR as F32e)
- [ ] F51q — files part done: `AuraAccessibilityService` (+ xml, string, proguard rule), `WidgetUpdateService` and `RingProgressView` deleted, PR #188 MERGED (6cd2f2e), 2026-12-01; spec docs/designs/fix-p6-android-dead.md. Rest: spec docs/designs/fix-f51q-rest.md (all five decisions accepted by the owner, 2026-12-01; two phases approved separately). **P1 done: PR #191 open (not merged), 2026-12-01**: `StopAdhanReceiver` (+ manifest, proguard), `SilentModeAutomation.kt`, the unreachable `ENABLE_SILENT` branch with `scheduleSilentOff` / `showSilentModeToast`, `loadPrayerIconForPrayer`, `calculatePrayerTimes` (+ `PrayerTime` class), `unregisterVolumeReceiver`; Dart tests T4/T6 in `test/contracts/f51r_extra_source_test.dart` edited (not in the spec; owner approved). **P2 done in part, same PR #191 (now 8 commits incl. the merge of `main`, not merged), 2026-12-01 (owner approved P2 separately)**: `FocusModeReceiver` `ACTION_FOCUS_COMPLETE` branch, never-called `createNotificationChannel`, the `focus_mode` channel and 5999 constants, 4 imports. **`FocusModeService` `ACTION_TASK_DONE` / `ACTION_TASK_NOT_DONE` are NOT removed any more:** after #180 (F51t) merged, the Done branch carries `TaskReminderCard.cancelForTask` and `TaskCardCancelTest` pins it, so the merge kept both (nothing sends them; removing them later would also edit that test, the owner's call). Notification 5999, channel `focus_mode` and prefs `aura_focus_mode` are marked RESERVED / unused in the contracts (not reused). Checks after the merge on the final branch: Kotlin 208 pass (0 failures), debug and release APK built, analyze 399 / 0 errors, full `flutter test` 1057 pass. Device checks D1 (adhan and vibrate-window buttons), D2 (Focus Mode end to end: timer, Done, ringer and DND restored, 3x Volume Up exit) and D3 (alarms after reboot) NOT run. `aura_focus_state` is NOT write-only (`FocusModeService.enableSilentMode` reads it); the docs are corrected in PR #191. Left alone by decision: `PrayerAlarmReceiver.kt` items, `DailyContentWidget.ACTION_DAILY_UPDATE`, the stale `TOGGLE_SILENT` manifest filter, stale comments. **Update 2026-12-06:** `main` (now including #194, 6701f8b) merged into `fix/f51q-rest` and pushed (447bc38); merge clean; `flutter analyze` 0 issues, full `flutter test` 1080 pass (Dart only; Kotlin tests and builds NOT rerun on this merge); merge-tree and search of the merged tree found no remaining reference to any removed symbol and `restoreRingerMode` (F51s) still called from both paths. **PR #191 still open: not merged until D1 and D2 pass on the nova 5T** (script: device-checks-F51s-F51t.md, section PR #191) **Device checks of PR #191 2026-12-07: D1 PASS (nova 5T), D2 PASS (nova 5T), D3 (reboot re-arms alarms) PASS on the emulator but FAIL on the nova 5T: after reboot + unlock Aura receives no BOOT_COMPLETED (no process, 0 alarms) even with App launch set to manual + auto-launch/secondary/background on and battery whitelisted; other apps get the broadcast. Treated as a Huawei/EMUI limit, needs an app-side fallback if it matters (separate item).**
- [x] F52o — DONE 2026-12-07: P2 (the three Kotlin stale comments, comments only) on `fix/f52o-p2` after #191 merged; P1 merged earlier (PR #199). Earlier notes: part done in PR #188 (MERGED, 6cd2f2e): `BackgroundServiceHandler.kt`, the duplicate `INTERNET` permission, the unused `quran_service` import, four junk files under `res/`. Also done in PR #190 (MERGED, 4319e2c; spec docs/designs/fix-p6-khatma-route.md): the unused `/khatma_dua` named route removed (re-checked: nothing pushes the name; the screen is still opened from the celebration screen by a direct `MaterialPageRoute`) and the stale `autoDispose` comment on `tasksProvider` fixed; full `flutter test` 1044 pass, analyze 414 / 0 errors. The dead variable `y` in `WirdService.undoComplete` is STALE: already gone, no code change. **Update 2026-12-06 (spec docs/designs/fix-f52o.md, Option A):** `PrayerTimesNotifier.updateNextPrayer` removed on `fix/f52o` (P1, owner approved; unit/source-tested; PR not opened yet). P2 (now done): the three Kotlin stale comments (`AdhanFullScreenActivity.kt:300`, `PrayerAlarmReceiver.kt:587–590`, `FocusModeReceiver` KDoc; edit-carefully files). PR #188 checks: full `flutter test` 1044 pass, analyze 413 / 0 errors, debug and release APK built, Kotlin unit tests 186 pass

---

## Deferred / follow-ups

- [x] fix/adhan-stop — keep tray "Stop Adhan" until playback ends + 30 s timeout fix: PR #182 MERGED, 2026-12-01; spec docs/designs/fix-adhan-stop.md; unit-tested only, device checks D1–D6 not run (debug build needed for the tray Test Notification item)
- [x] fix/windows-location — Windows location chain (manual, cached, IP lookup, stale, Mecca default): PR #183 MERGED, 2026-12-01; spec docs/designs/fix-windows-location.md; unit-tested only, device checks W1–W6 not run; whether `ipapi.co` answers from the owner's PC is UNVERIFIED
- [x] MIN-1 — minSdk raised to 29 (Android 10): PR #194 MERGED (merge 6701f8b), 2026-12-06; spec docs/designs/raise-min-sdk.md; before merge: `flutter analyze` 0 issues, full `flutter test` 1081 pass on the branch merged with `main`; release APK built earlier (aapt sdkVersion 29), NOT installed on a phone; Play Console Android 7-9 share NOT checked yet (phones below Android 10 stop being offered the app after the next upload); APK size 93.4 MB vs 88.8 MB not investigated; MIN-2 (remove old SDK_INT branches) is optional and not started
- [ ] Check Play Console Android 7-9 device share before the next Play upload (after MIN-1)
- [ ] Remove tray_quit_log.txt temp file (after owner go-ahead)
- [ ] Play Store upload — one final release after all edits done (new version + build > 60)
- [ ] F55 pin-tasks — parked until feature work starts (branch wip/crazy-haibt-tasks deleted 2026-11-28, last commit e4b1d5c)
- [x] F56 — silent-mode window restore overwrites Focus: with a Focus session running, an adhan saves ringer 0 (Focus's DND reads as silent); at the 20-min window end `SilentOffReceiver` writes 0 and turns DND on while Focus is still running instead of skipping. Found by F51s D5 step 3, 2026-12-07: FAILED on the nova 5T and REPRODUCED on the Android 14 emulator (adhan 16:36:00, window end 16:56:00, Focus end 17:00:00 restored ringer 2 / zen off). Cause: restore only checks "is the ringer still vibrate?" (see docs/designs/fix-silent-restore-focus.md, Option A). Needs a spec; P2 candidate FIXED in PR #203 (c55b5bf): the restore also skips while a Focus session is running (spec docs/designs/fix-silent-restore-focus-running.md). Device check PASSED on the Android 14 emulator, 2026-12-07 (debug build of main): adhan 16:36:00 saved ringer 0, window end 16:56:00 logged "Restore of 0 skipped (ringer mode 1, focus running: true)", ringer stayed 1 until Focus ended 17:00:00 (then 2, zen off). Not run on the nova 5T
- [ ] F57 — Lock Task violations in Focus: `AdhanFullScreenActivity` (nova 5T, Maghrib adhan during Focus: adhan audible, screen never shown) and `AzkarFullScreenActivity` (emulator 16:52) are blocked by the pinned Focus screen. Found 2026-12-07 during F51s D5; needs a decision on what Focus should allow
- [ ] F58 — nova 5T (EMUI) gets no BOOT_COMPLETED for Aura: after reboot + unlock no process and 0 alarms until the app is opened, even with App launch = manual (auto-launch, secondary launch, background all on) and the battery whitelist. PR #191 D3 FAILED on the phone, PASSED on the emulator (alarms re-armed, notification 9999 back). Found 2026-12-07; possible app-side fallback (periodic WorkManager re-arm / re-arm on next app start); product decision
- [ ] F59 — `NativeNotificationReceiver` alarm is missing after a reboot on both the phone and the emulator, and the emulator went from 15 prayer alarms before to 10 after the reboot. Found 2026-12-07 during #191 D3; not investigated (may be expected, check first)
- [ ] F60 — Next Task widget Done: log "Done streak: task list unavailable, streak unchanged (TimeoutException after 3 s)" (task completes, streak not updated at that moment); and a `task_reminders` `ranker_group` summary notification (id 2147483647) lingers after the task card is gone. Both found 2026-12-07 during F51t D1/D4 on the emulator; not investigated
