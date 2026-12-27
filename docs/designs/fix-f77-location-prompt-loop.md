# Fix: the location prompt comes back forever after "No thanks" (F77)

- **Status:** Option A approved by the owner 2026-12-23 ("approve phase f77-p1"); implemented on `fix/f77`. 1110 Dart tests
  pass, analyze 0 issues; device results are below
- **Date:** 2026-12-23
- **Level:** C for the code; this document is level A
- **Finding:** F77 (HIGH). Found on an Android 17 emulator with release 1.2.0+61; also in 1.1.0

## Problem

When Google's "Location Accuracy" setting is off, Aura shows Google's prompt to turn it on. A user who taps "No thanks"
gets the same prompt again at once, without end, and cannot use the app.

## Cause (VERIFIED in code; the loop was seen on the emulator)

1. `LocationService.getCurrentPosition` (`location_service.dart:84`) asks Google Play services for a position. With the
   setting off, the geolocator plugin (`geolocator_android` 4.6.2, `FusedLocationClient`) opens Google's prompt.
2. "No thanks" makes the plugin throw `LocationServiceDisabledException`. `getBestLocation` turns it into "No location
   available".
3. Closing the prompt resumes the app, and `main_wrapper_screen.dart:102` invalidates `prayerTimesProvider` on resume.
4. The new notifier starts without a location, because the 15-minute cache is a field of the old notifier
   (`prayer_times_provider.dart:75`). It asks for the position again, so step 1 repeats.

**Who is affected:** Android users with Google Play services, location on, permission granted and Location Accuracy off.
Aura does not save the phone's location between resumes, so from the code this can hit existing users too, not only new
ones. That part is INFERRED and was not tested. With device location off there is no prompt and no loop (seen on the emulator).

## Options

### A (recommended): ask once, then use the phone's own location service

- Google's prompt may appear once per app start. After a refusal, Aura stops using the call that shows the prompt.
- It then gets the position from Android's built-in location service (`forceAndroidLocationManager: true`), which never
  shows this prompt. In this order:
  1. the phone's last known position, if it is at most 15 minutes old (the same limit as the existing cache);
  2. a new position, waiting at most 10 seconds;
  3. the last known position of any age;
  4. otherwise the same "No location available" error as today.
- Calls that arrive while the prompt is open share the same request, so a resume cannot open a second prompt.
- Nothing changes for users who have the setting on or accept the prompt.

**Weak points**
- Built-in GPS can be slow or fail indoors. If the phone has never had a position, the user still sees no prayer times,
  but can use the app.
- An old last known position can be wrong after travel. Slightly old is better than no prayer times, and the next
  successful position replaces it.

### B: never use Google's location service

Removes the prompt completely, but every user gets the slower built-in service. Not recommended.

### C: only stop the repeated prompt

Smallest change, but a user who declines gets no prayer times and no adhan. Not recommended.

### D: stop reloading prayer times on resume

Breaks the loop, but the reload also keeps the day change, the next prayer and the alarms up to date. Not recommended.

## Decisions (owner, 2026-12-23: all three as recommended)

1. Option A, B, C or D? (recommended: A)
2. After a refusal, may Google's prompt appear again the next time the app starts? (recommended: yes, once per start.
   Never asking again would need a new prefs key.)
3. Does this fix block the 1.2.0 Play upload? (recommended: yes. The version stays 1.2.0+61, because 61 was not uploaded.)

## Files (Option A)

- `lib/core/services/gps_locator.dart` (new): the ask-once rule and the fallback order, with the plugin calls passed in
  so that tests can replace them
- `lib/core/services/location_service.dart`: `getBestLocation` uses it on Android; permission checks stay as they are.
  Desktop and iOS paths do not change
- `test/core/services/gps_locator_test.dart` (new)
- `.project-docs/modules/prayer.md` and the services README

`main_wrapper_screen.dart` and `prayer_times_provider.dart` are not edited. The Qibla screen also uses
`getBestLocation`, so it gets the fix without its own change.

Contracts: no change to prefs keys, notification IDs, channels, MethodChannels, intent extras, Firestore paths or log
tags. No new UI text and no new dependency.

## Tests (written first)

| Test | Expected |
| --- | --- |
| T1 | The setting is on: the Google call is used and the fallback is never called |
| T2 | Refused once: later calls never use the Google call again |
| T3 | Two calls at the same time: one Google call, both get the same result |
| T4 | A resume during the refusal, before or after the error arrives: still one Google call |
| T5 | Fallback uses a last known position of 15 minutes or less without waiting for a new one |
| T6 | Older last known position: a new position wins; on timeout the older one is used |
| T7 | No position at all: the same error as today |
| T8 | Another error, such as a denied permission, does not count as a refusal |

Then `flutter analyze` with 0 issues and all Dart tests. No Kotlin code changes.

## Device checks

| Step | Description | Where |
| --- | --- | --- |
| D1 | Clean install, Location Accuracy off, "No thanks": the prompt does not return and the app is usable | Android 17 emulator |
| D2 | After D1, with a GPS position set: prayer times appear and the prayer alarms are armed | same |
| D3 | Home and back five times: no prompt. Force-stop and reopen: at most one prompt | same |
| D4 | Location Accuracy on: times load as before, without a prompt | needs the owner's OK to accept Google's prompt on the emulator |
| D5 | Normal start and resume | nova 5T |

### Results 2026-12-24 (run by Claude, release build c6a6416, Android 17 emulator, guest mode)

| Step | Result |
| --- | --- |
| D1 | PASS: one "No thanks", no second prompt, app usable |
| D2 | PASS: Fajr 6:23 AM and the city shown; 15 `PrayerAlarmReceiver` alarms armed |
| D3 | PASS: five resumes, no prompt; one prompt after force-stop and reopen |
| D4 | NOT run (Google's prompt not accepted) |
| D5 | PASS on the nova 5T (owner-observed, clean install of the release APK) |

## Rollback

Revert the PR. No stored data changes.

## Not in scope, noticed while reading

- The home screen shows "Loading..." without end when there is no location, instead of saying why.
- Whether refusing the Android location *permission* can also repeat the request on resume is UNVERIFIED. Android itself
  stops showing that request after repeated refusals.
