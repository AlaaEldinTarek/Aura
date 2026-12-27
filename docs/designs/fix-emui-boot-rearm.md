# Fix: prayer alarms are not re-armed after a reboot on Huawei EMUI (work-queue "F58")

- **Status:** Draft, not reviewed. Product decision needed (below) before any code
- **Date:** 2026-12-07
- **Level:** C for the code; this document is level A
- **Finding ID:** the queue calls this "F58", but `findings.md` already has a closed F58 (Quran reader zoom buttons). Pick a free ID before filing
- **Found by:** PR #191 device check D3, 2026-12-07

## Problem

After a reboot the app re-arms its alarms from `PrayerBootReceiver` (BOOT_COMPLETED and five more actions, 30 s delay,
`PrayerBootReceiver.kt`). On the nova 5T (EMUI) the receiver never runs: after reboot and unlock there is no Aura
process and no alarm until the user opens the app, even with App launch set to manual (auto-launch, secondary launch,
background all on) and the battery whitelist (VERIFIED on the device, 2026-12-07). The same check passes on the Android
14 emulator (alarms re-armed, notification 9999 back). Consequence: after a reboot the phone gives no adhan until the
app is opened.

The manifest already lists every boot action seen on other OEMs, so adding more actions will not help: EMUI is not
delivering the broadcast to the app at all.

## Options

### A: re-arm from a signal EMUI does deliver (recommended to try)

Widget providers get `onUpdate`/`onEnabled` when the launcher rebinds widgets after boot, usually without a
BOOT_COMPLETED to the app. `AllPrayersWidget`, `DailyContentWidget` and `TasksWidget` already exist
(`AppWidgetProvider`). Their `onUpdate` could call the same re-arm used at boot (guarded: only when the alarms are
missing, session gate as in `PrayerBootReceiver`).
- Works only if the user has a widget on the home screen (UNVERIFIED that EMUI delivers `onUpdate` to a stopped app
  after boot; must be device-checked before relying on it).
- Cheap, no new permission, reuses `reschedulePrayerAlarms`.

### B: tell the user

Detect EMUI/Huawei and show a one-time note (Settings or after install): "after a reboot, open Aura once so the adhan
alarms are set". Needs Arabic and English strings (rule: keep both). No code path risk, but the adhan is still missed
until the user acts.

### C: periodic WorkManager re-arm

`PrayerRecalcWorker` already runs periodically, but WorkManager itself restarts after reboot through a BOOT_COMPLETED
receiver, so it is blocked on the same phones. Not a fix on its own.

### D: leave as is

Document as an EMUI limitation. The emulator and other OEMs are fine.

## Open decisions (owner)

1. Which option: A (try the widget route, device-check it), B (user note), A + B, or D?
2. If A: is it acceptable that it only helps users who keep an Aura widget on the home screen?
3. Finding ID (clash above).

## Files (Option A + B, estimate)

- `PrayerWidgets.kt`, `DailyContentWidget.kt`, `TasksWidget.kt` (call a shared "re-arm if missing")
- `PrayerBootReceiver.kt` (extract the re-arm body so the widgets and the receiver share it)
- Dart/ARB strings for the note (B only)
- Tests: source-text for the shared re-arm and the session gate

## Device check

| Step | Description |
| --- | --- |
| D1 | nova 5T, an Aura widget on the home screen: reboot, unlock, do not open the app; after about 1 minute `dumpsys alarm` lists the prayer alarms |
| D2 | Same without any widget: expected to still fail (documents the limit) |
| D3 | Emulator regression: boot re-arm still works, no duplicate alarms |

## Owner decisions

- 2026-12-08: Option A (re-arm from widget `onUpdate`, only when the alarms are missing, behind the session gate). Only helps users who keep an Aura widget; accepted. No user note (B not chosen). Finding ID still to pick. D1 needs the nova 5T and the owner's go-ahead for the phone (device checks are emulator-only until told). Code needs "approve phase <name>" (suggested: f58-p1).
- 2026-12-08: owner approved phase f58-p1. Implemented on `docs/f58-decisions`: `PrayerRescheduler.rearmIfMissingAsync` (session gate, then a `FLAG_NO_CREATE` check for any future-time prayer without an alarm, then `rescheduleFromSavedTimes`, on a worker thread under `goAsync`) called from the `onUpdate` of the three widgets in the spec plus `NextTaskWidget` (one extra provider, same Aura widget family). Kotlin unit tests pass (new `EmuiWidgetRearmTest`), `flutter test` 1100 pass. Device checks D1-D3 NOT run: D1 needs the nova 5T (owner go-ahead, and it is not yet known that EMUI delivers `onUpdate` to a stopped app after boot), D3 can run on the emulator after a build.
