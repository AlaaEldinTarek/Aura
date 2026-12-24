# Fix: the adhan is silent when the media volume is low (F78)

- **Status:** Approved by the owner 2026-12-24 ("approve phase f78-p1", all three as recommended); implemented on `fix/f78`
  (5386596). 252 Kotlin and 1110 Dart tests pass, analyze 0 issues; device results are below
- **Date:** 2026-12-24
- **Level:** C for the code; this document is level A
- **Finding:** F78. Seen by the owner on the nova 5T with release 1.2.0+61; the owner wants it fixed before the Play upload

## Problem

The adhan plays at the media volume. A user who turns down a video and forgets hears no adhan.

## Cause (VERIFIED in code)

`AdhanPlayer.kt` creates its `MediaPlayer` in three places (`:226`, `:264`, `:379`) without audio attributes, so Android
treats the adhan as media. The backup volume listener (`:46-69`) also watches only the media volume.

## Options

### A (recommended): play the adhan as an alarm

- All three players get the alarm audio attributes before `prepare()`. The adhan then follows the phone's alarm volume.
- The reciter preview uses the same players, so it plays as loud as the real adhan.
- The backup volume listener watches the alarm volume instead of the media volume.
- On the adhan screen, the volume press that stops the adhan does only that. Today the same press also goes on to the
  system and can change a volume. Without this, stopping the adhan could make the next one quieter.

**What users will notice**
- Alarm volume low: quiet adhan. On the nova 5T the alarm volume cannot go below 1 of 15.
- Someone who keeps media at zero to silence the adhan will hear it again. The adhan switch in Settings still turns it off.
- With headphones, Android normally plays alarms from the phone's speaker as well. Today the adhan plays only in the
  headphones. (Android behavior, not tested here.)
- Under Do Not Disturb, the phone's rule for alarms applies instead of its rule for media.

### B: stay on media and raise the media volume during the adhan

Changes the user's own volume and must restore it, also after a crash. A video or music would get loud too. Not recommended.

### C: stay on media and warn when it is low

Needs new UI and text, and does not help when the phone is not in the user's hand. Not recommended.

## Decisions (owner, 2026-12-24: all three as recommended)

1. Option A, B or C? (recommended: A)
2. With headphones connected, is it OK that the adhan is also heard from the phone's speaker? (recommended: yes, like an
   alarm clock)
3. Add one line about this to the release notes? (recommended: yes; proposed text below)
   - en: `• The adhan now follows the alarm volume.`
   - ar: `• صوت الأذان يتبع الآن مستوى صوت المنبّه في هاتفك.`

## Files (Option A)

- `android/app/src/main/kotlin/com/aura/hala/AdhanPlayer.kt`: attributes, backup listener, comments
- `android/app/src/main/kotlin/com/aura/hala/AdhanFullScreenActivity.kt`: `onKeyDown` (`:298`) consumes the press that stops
  the adhan; other presses work as today
- `android/app/src/test/kotlin/com/aura/hala/AdhanVolumeTest.kt` (new)
- `.project-docs/modules/notifications-native.md` and the release notes

`PrayerAlarmReceiver.kt` is not edited. Azkar, reminder and task sounds do not change. Windows does not change.

Contracts: no change to prefs keys, notification IDs or channels, MethodChannels, intent extras, Firestore paths or log
tags. No new dependency. The version stays 1.2.0+61, because 61 was not uploaded.

## Tests (written first; source checks, like the existing `AdhanPlayer` tests)

| Test | Expected |
| --- | --- |
| T1 | Each `MediaPlayer()` in `AdhanPlayer.kt` gets the alarm attributes before its `prepare()` |
| T2 | The backup listener reads and compares the alarm volume; no `STREAM_MUSIC` use is left in the code |
| T3 | `onKeyDown` returns `true` when it stopped the adhan and calls `super` otherwise |

Then all Kotlin tests, all Dart tests, and `flutter analyze` with 0 issues.

## Device checks

| Step | Description | Where |
| --- | --- | --- |
| D1 | Media at 0, alarm volume normal: the adhan plays on the alarm stream (`dumpsys audio`) | Android 17 emulator |
| D2 | Adhan screen open: a volume key stops the adhan, and the alarm volume is unchanged | same |
| D3 | Screen locked, and another app in front: a volume key stops the adhan, and the alarm volume is unchanged | same |
| D4 | Media at 0: the owner hears the adhan, and a volume key stops it | nova 5T |
| D5 | The reciter preview plays, and a volume key stops it | nova 5T |
| D6 | Headphones: where the adhan is heard | nova 5T, if headphones are available |

D3 matters most: the media session that catches the keys in the background was only used with media sound so far.

### Results 2026-12-24 (run by Claude, release build 5386596, Android 17 emulator)

| Step | Result |
| --- | --- |
| D1 | PASS: media at 0, the adhan player runs with `USAGE_ALARM`, alarm volume 6 of 7 (the sound itself cannot be heard) |
| D2 | PASS: the key stopped the adhan; alarm and media volume unchanged |
| D3, another app in front | PASS: the media session stopped the adhan; alarm and media volume unchanged |
| D3, screen off | FAIL in the simulation: the key did not stop the adhan. The build before this fix does the same, so it is not a regression. A real button works on the nova 5T (below) |
| D3, screen off, real button | PASS on the nova 5T (owner-observed) |
| D4, D5 | PASS on the nova 5T (owner-observed) |
| D6 | PASS on the nova 5T (owner reported OK: the phone's speaker plays too, as expected) |

## Rollback

Revert the PR. No stored data changes.
