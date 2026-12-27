# Fix: Flutter-scheduled native notifications are not re-armed after a reboot (work-queue "F59")

- **Status:** Draft, not reviewed. Needs owner decisions (below) and the phrase "approve phase <name>" before any code
- **Date:** 2026-12-07
- **Level:** C for the code; this document is level A
- **Finding ID:** the queue calls this "F59", but `findings.md` already has a closed F59 (logout keeps local data). Pick a free ID before filing
- **Found by:** PR #191 device check D3, 2026-12-07 (queue item said "may be expected, check first")

## Verdict on "may be expected": no, it is a real gap

After a reboot Android drops every alarm. `PrayerBootReceiver` re-arms the prayer alarms (via
`PrayerRescheduleService`), the daily summary, the Jumu'ah reminder, the recalc alarm and the worker
(`PrayerBootReceiver.kt`). It does NOT re-arm the alarms owned by `NativeNotificationReceiver`.

Those are created only from Dart: `NativeNotificationReceiver.schedule(...)` has exactly one caller,
`MainActivity.kt:687`, reached through the `scheduleNativeNotification` channel call from five places in
`notification_service.dart` (:386 pre-prayer reminder, :487, :883, :1095, :1152). VERIFIED by search (2026-12-07). Until
the user opens the app after a reboot, none of these fire. This matches the device observation on the emulator: 15
alarms before the reboot, 10 after (the drop is consistent with the five Dart-scheduled reminders; the exact set was not
listed, UNVERIFIED), and on the phone the alarm was also missing (there the boot broadcast does not arrive at all, see
the EMUI boot spec `fix-emui-boot-rearm.md`).

User impact: after a reboot the 10-minute prayer reminders, tracking reminders and task/Wird reminders silently stop
until the app is opened.

## Options

### A: remember each scheduled notification and replay it at boot (recommended)

`NativeNotificationReceiver.schedule` already receives every parameter needed. Save one record per notification id in
the app's prefs (id, title, body, channel, trigger time, repeatDaily, language flag, prayer name/time, kind and
counts). `PrayerBootReceiver` (inside the existing 30 s delayed block, behind the F70 session gate) replays them:
- a repeating record whose trigger time is past is rolled forward by whole days to the next future time;
- a one-shot record whose time is past is dropped;
- `cancel(context, id)` and the F70 `cancelSpecs()` cleanup delete the record too, otherwise a signed-out user's
  reminders would come back after a reboot.
- Risk: stale text (a title saved in the old language); acceptable because the app rewrites every record the next time
  it opens and re-schedules.

### B: have the app re-schedule on first open

Already how it works today; it is the gap itself.

### C: leave as is

Reminders resume only after the user opens the app.

## Open decisions (owner)

1. Option A or C?
2. Should one-shot task reminders in the past be dropped (recommended) or fired once at boot?
3. Finding ID (clash above).

## Files (Option A, estimate)

- `NativeNotificationReceiver.kt` (save/delete records, a `replayAll(context)` used at boot)
- `PrayerBootReceiver.kt` (call `replayAll` after the session gate)
- `AlarmCleanup.kt` (clear the records with the cancel table)
- Tests: pure roll-forward rule (repeat/one-shot/past), source-text that `cancel` and the cleanup delete records
- Docs: `.project-docs/modules/notifications-native.md`

## Device check

| Step | Description |
| --- | --- |
| D1 | Emulator: note the `NativeNotificationReceiver` alarm count in `dumpsys alarm`, reboot, unlock, do not open the app; after about 1 minute the same alarms are back |
| D2 | Sign out (or guest cleanup), reboot: no reminder alarms come back (F70 regression) |
| D3 | A one-shot reminder in the past is not fired at boot |
