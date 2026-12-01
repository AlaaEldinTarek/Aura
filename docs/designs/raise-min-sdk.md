# Raise the minimum Android version (MIN-1)

Status: DRAFT, value chosen: owner picked Android 10 (API 29) on 2026-12-01; NOT yet approved (needs "approve phase MIN-1") · Level C for MIN-1 (`android/app/build.gradle.kts`; needs "approve phase MIN-1") ·
docs (A) for the doc updates · branch `chore/min-sdk` from `main` · no EGM review (one config line)

## Why
Owner question (2026-12-01): Android 7 is very old; do we still need it? Today the app does not choose its own minimum:
`android/app/build.gradle.kts:45` is `minSdk = flutter.minSdkVersion`, which Flutter 3.38.7 resolves to **24 (Android 7.0)**
(VERIFIED in `reference/device-checklist.md:16-19`, installed APK reported minSdk 24). Support target in STATE: "current
minSdk and newer".

Two facts that matter for the choice:
- **The lowest phone the owner tests is the nova 5T, API 29.** Nothing from API 24 to 28 has ever been tested
  (`device-checklist.md:20`, UNVERIFIED). We already claim to support those versions without seeing them run.
- The code carries version branches for old Android: about 38 `VERSION_CODES.M` (API 23), 23 `.O` (API 26), 2 `.O_MR1`
  (API 27) and 1 `.Q` (API 29) mentions in `android/app/src/main/kotlin`. Every `M` branch is already dead at minSdk 24.

## Decision 1 (owner): the new minimum. CHOSEN 2026-12-01: option C, Android 10 (29)
Still open: the owner has not shown the Play Console device numbers for Android 7-9; the choice was made without them.
Fill this from the Play Console device statistics for Aura (share of installs on Android 7 / 8 / 9). I cannot see them.

| Option | Android | What drops | What it gets us |
| --- | --- | --- | --- |
| A. Keep | 7.0 (24) | nothing | no work; keeps untested 24-28 in the support claim |
| B. 26 | 8.0 | Android 7 | notification channels always exist; the ~23 `O` branches become dead |
| C. 29 | 10 | Android 7, 8, 9 | the support claim equals what the owner tests (nova 5T); `O`, `O_MR1`, `Q` branches dead |

Recommendation: **C if Play Console shows Android 7-9 is a small share of installs; otherwise B.** A is acceptable if the
numbers show many users on old phones. (This is advice on a product choice, not a technical requirement.)

## Fix (MIN-1)
- `android/app/build.gradle.kts:45`: `minSdk = flutter.minSdkVersion` becomes `minSdk = 29`, with a
  one-line comment pointing to this spec. `compileSdk` and `targetSdk` stay as they are (36).
- Nothing else in `lib/`, `pubspec.*` or the manifest changes. Old-version branches are NOT removed in this phase: they
  become dead code but still behave correctly.
- Docs in the same change: `STATE.md` line 3-4 (minSdk and support target), `reference/device-checklist.md:12-20`
  (supported range; the "API 24-28 UNVERIFIED" note goes away for the dropped versions).
- Release note: the next Play upload no longer reaches phones below the new minimum. Phones that already have the app keep
  the version they have; they do not get updates. Tell the owner before the upload (no store text is written here).

## Not changed
Behavior on every supported phone, notification ids and channels, prefs, Firestore paths, the Windows build (`msix`), the
Android 12+ gates from `fix-a34-ui.md` (`useCompactCollapsed`, the planned A34-4): they target API 31+ and stay needed
whatever the new minimum is (29 or 30 phones still exist above it).

## Optional follow-up (MIN-2, separate approval, not part of MIN-1)
Remove the dead `SDK_INT` branches, file by file, behavior-preserving. Risk: several are in "edit carefully" files
(`PrayerAlarmReceiver.kt`, `DailySummaryReceiver.kt`), and a wrong deletion changes alarm behavior. Recommendation: do NOT
do MIN-2 now; dead branches cost nothing at run time. If wanted later, one PR per file group with the Kotlin tests.

## Tests and verification
- Build: `flutter build apk --release --obfuscate --split-debug-info=build/debug-info` (a plugin that needs a HIGHER minSdk
  than ours would fail the manifest merge: `UNKNOWN` until built).
- Check the built APK reports the new value: `aapt dump badging build/app/outputs/flutter-apk/app-release.apk | grep sdkVersion`
  must show `sdkVersion:'29'` (a tool check, not a unit test).
- `flutter analyze` (no new issues), `flutter test`, `./gradlew :app:testDebugUnitTest`.
- Devices (owner): install and open on the nova 5T (API 29) and the Galaxy A34 (API 36); prayer notification, adhan and the
  Focus Mode screen still work. No Android 8-9 phone is needed: they are no longer supported.
- A phone below the new minimum must NOT see the app in Play (Play Console device catalog); that is checked in the Console.

## File boundary
`android/app/build.gradle.kts` (one line), `.project-docs/STATE.md`, `.project-docs/reference/device-checklist.md`, this spec.

## Commit
1. "Set the minimum Android version to 29 (MIN-1)" with the Gradle line and the doc updates.
