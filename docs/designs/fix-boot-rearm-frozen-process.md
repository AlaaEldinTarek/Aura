# Fix: the 30 s boot re-arm can be frozen before it runs (Android 14 cached-app freezer)

- **Status:** Draft, not reviewed. Owner decisions needed (below) before any code
- **Date:** 2026-12-07
- **Level:** C for the code; this document is level A
- **Finding ID:** none yet. Pick a free ID (the queue numbers F56-F60 clash with closed findings in `findings.md`)
- **Found by:** F59 device check on the emulator (Aura_Android14_API34), 2026-12-07
- **Related:** `fix-boot-start-service.md` (options 1-3 there, 2026-11-14), `fix-emui-boot-rearm.md` (EMUI does not deliver the broadcast at all), `fix-native-notif-boot-rearm.md` (F59, merged in PR #209)

Labels: **VERIFIED** (seen in code or on a device in this check), **GUESS** (reasoning or recalled Android behavior, not run).

## Problem

`PrayerBootReceiver.onReceive` does its first, silent-mode step at once and then defers everything else with
`Handler(mainLooper).postDelayed({ ... }, 30000)` (`PrayerBootReceiver.kt:63-76`). The deferred block holds every
re-arm: prayer alarms (`PrayerRescheduleService`), daily summary, Jumu'ah reminder, foreground service,
`DailyRecalcReceiver`, `PrayerRecalcWorker`, and since F59 the replay of saved native notifications.

Nothing keeps the process alive between `onReceive` returning and the 30 s timer firing (no `goAsync()`, VERIFIED, the
earlier spec already found 0 uses).

**Observed (VERIFIED, emulator, Android 14, F59 device check):** after a reboot the receiver ran (`Boot event received`
logged), but the 30 s block never ran. The process was frozen at the 30 s mark by the cached-app freezer and thawed only
when the app was launched by hand; the replay then worked, but only after the user opened the app. Consequence: after
a reboot no alarm is armed until Aura is opened, even on a phone that delivers BOOT_COMPLETED correctly.

This is a different failure from `fix-emui-boot-rearm.md` (the broadcast never arrives on EMUI). Both end with "no adhan
until the app is opened", but this one hits devices where the broadcast is delivered.

Not yet checked on the nova 5T (Android 10, no freezer; GUESS: the freezer does not apply there, so the earlier
EMUI observation of the block running after a boot with auto-launch on is consistent).

## Options

### A: do the cheap re-arms synchronously in `onReceive`, keep the delayed block for the rest (recommended)

Move the pieces that only touch `AlarmManager` and preferences ahead of the delay: `rescheduleDailySummary`,
`rescheduleJumuahReminder`, `DailyRecalcReceiver.schedule`, `NativeNotificationReceiver.replayAll` (all behind the
session gate). Keep `reschedulePrayerAlarms`, `restartForegroundService` and `PrayerRecalcWorker.schedule` in the delayed
block, as a second pass (all idempotent).
- Removes the dependency on the timer for everything that does not need a started system.
- Does not fix the prayer alarms themselves, which are re-armed by the foreground service `PrayerRescheduleService`.

### B: start the prayer reschedule at once as well

As A, and also call `reschedulePrayerAlarms` in `onReceive`. This is the case that matters most (the adhan).
- Fully removes the timer dependency for the adhan.
- Risk (GUESS, from the Android documentation): from Android 15 a `dataSync` foreground service cannot be started from
  BOOT_COMPLETED; `PrayerRescheduleService` is `dataSync`. The target SDK and the service type need checking before
  relying on it. If it is blocked, the prayer re-arm would have to move off that service (a plain
  `NativePrayerCalculator` + alarm call on a background thread under `goAsync()`).
- The earlier spec noted the 30 s delay may protect something that needs a fully started system. The reason was never
  recorded (UNKNOWN). Device-check D2 below is meant to find out.

### C: replace the Handler timer with an alarm or WorkManager job

`AlarmManager.setExactAndAllowWhileIdle` fires even if the process was frozen (it wakes it), so the delay can stay
without relying on the live process. WorkManager would also survive, but it re-enqueues from the same BOOT_COMPLETED
receiver, so it adds nothing over the alarm.
- Keeps the 30 s delay if there is a real reason for it.
- One more alarm and one more receiver to maintain; tests are source-text only.

### D: leave as is

Document that after a reboot the user opens Aura once. Weak: the adhan is the app's main job.

## Open decisions (owner)

1. A, B (recommended), C or D?
2. If B: is `dataSync` from BOOT_COMPLETED an accepted risk on Android 15, or should the prayer re-arm leave the
   foreground service?
3. Finding ID.

## Files (Option B, estimate)

- `PrayerBootReceiver.kt` (split `onReceive` into an immediate step and a delayed second pass; shared helper so both
  call the same code)
- `PrayerRescheduleService.kt` only if the Android 15 check shows the service type is blocked
- Tests: source-text that the immediate step runs the alarm re-arms before `postDelayed`, and that the session gate
  still guards both passes

## Device check

| Step | Description |
| --- | --- |
| D1 | Emulator (Android 14): reboot, do not open the app; at +10 s `dumpsys alarm` lists the prayer alarms and `aura_native_notif_records` entries (before the 30 s mark) |
| D2 | Same at +90 s: no duplicates after the second pass, notification 9999 present, no errors in logcat |
| D3 | Signed-out (no session) boot: nothing armed in either pass |
| D4 | nova 5T regression (auto-launch on, app not opened): behavior unchanged |
- 2026-12-08: owner approved phase boot-rearm-b (Option B). Implemented on `fix/boot-rearm-immediate`: `PrayerRescheduler` (shared re-arm, no service), `PrayerBootReceiver` re-arms at once under `goAsync` behind the session gate and again after 30 s (plus the foreground service and the worker); the receiver no longer starts `PrayerRescheduleService`, so the Android 15 dataSync-from-boot risk no longer applies to the prayer re-arm. Kotlin tests pass (new `BootRearmImmediateTest`, T7 in `F51eghklTest` now reads `PrayerRescheduler.kt`). Device checks D1-D4 NOT run (emulator only, needs a build).
