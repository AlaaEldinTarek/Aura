# Feature: "Share Aura" and "Rate Aura" in Profile

- **Status:** p1 and p2 approved by the owner 2026-12-30 ("approve phase share-rate-p1", "approve phase share-rate-p2");
  implemented on `feature/share-rate`. 1180 Dart tests pass, analyze 0 issues; device results are below
- **Date:** 2026-12-30
- **Level:** C for the code; this document is level A
- **Source:** Testers Community feedback report on the closed test (items 2 and 3)

## Problem

The testers asked for a way to share the app and a way to rate it. VERIFIED in code:

- **Share:** the profile and khatma screens share an image (`captureAndShare`) with empty text and no link to the app.
- **Rate:** `RatingService.maybeRequest` shows Google's rating prompt at most once, 7 days or more after install. There is
  no button.

The draft production-access answers say both buttons were added. That must be true before the answers are sent.

## Design

p1 put the section at the end of Settings. p2 moved it to Profile, because it was hard to find there (see p2 below). A
"Support Aura" section, shown on Android only, with two tiles:

| Tile | On tap |
| --- | --- |
| Share Aura | Opens the system share sheet with a short text and the Play link |
| Rate Aura | Opens Aura's page in the Play Store (`InAppReview.openStoreListing()`) |

- The rate tile does not use `requestReview()`: the plugin's README says not to call it from a button, because Google
  limits how often the prompt appears and a tap could do nothing.
- The tile does not change `rating_prompt_shown`, so the automatic prompt works as before.
- Both calls are in `try-catch`. On failure the user sees an `AuraAlert` error message.
- Both plugins (`share_plus` 7.2.2, `in_app_review` 2.0.12) are already in the app. `pubspec.lock` does not change.

**Known limit:** on 2026-12-30 the public Play page returns "not found", because the app is only in closed testing. Until
production is granted, the link is expected to work only for testers.

### p2 (owner, 2026-12-30)

- The section is in the Profile tab, after the Settings section, and no longer in Settings.
- Guests see it too, under the login prompt. They could not reach it in p1: the only way to `/settings` is the signed-in
  Profile.
- The khatma image and the prayer streak image are shared with the same text and Play link. On Windows the image is only
  opened as a file, as before.
- The achievements button in the English Profile shows "Show all (+29)" instead of "Show all (+٢٩+)".
- No repeated reminder to rate or share: Google's automatic prompt stays the only one.

## Texts (approved)

| Key | English | Arabic |
| --- | --- | --- |
| `support_section_title` | Support Aura | ادعم هالة |
| `support_share_title` | Share Aura | شارك هالة |
| `support_share_subtitle` | Send the app link to family and friends | أرسل رابط التطبيق لأهلك وأصدقائك |
| `support_rate_title` | Rate Aura | قيّم هالة |
| `support_rate_subtitle` | Tell us what you think on Google Play | اكتب لنا رأيك على Google Play |
| `support_share_message` | Aura: prayer times, Quran, azkar and tasks in one app. | هالة: مواقيت الصلاة والقرآن والأذكار والمهام في تطبيق واحد. |
| `support_error` | Could not open it. Please try again. | تعذّر الفتح. حاول مرة أخرى. |

The link goes on its own line after the message: `https://play.google.com/store/apps/details?id=com.aura.hala`

## Decisions (owner, 2026-12-30: approved with the phase)

1. The texts above.
2. Android only. The Windows app has no Play page.
3. Version: 61 (1.2.0) is already on the closed testing track (Play Console, dated Dec 24 7:36 AM), so the next upload is
   1.2.1+62. Changing it is a separate release step.

## Files

- `lib/core/constants/app_constants.dart`: the Play link
- `lib/core/services/app_support_service.dart` (new): `shareApp` and `openStorePage`, with the plugin calls passed in so
  that tests can replace them
- `lib/features/profile/support_aura_section.dart` (new) and `profile_screen.dart`: the section, the streak image text and
  the "Show all" digits
- `lib/core/utils/share_util.dart` and `lib/features/quran/khatma_celebration_screen.dart`: text with the shared image
- `assets/translations/en.json` and `ar.json`: the seven keys, and "Show all" in English
- `test/core/services/app_support_service_test.dart` and `test/features/profile/support_aura_section_test.dart` (new)
- The READMEs of `lib/core/services`, `lib/core/utils` and `lib/features/profile`

Contracts: no change to prefs keys, notification IDs, channels, MethodChannels, intent extras, Firestore paths or log
tags. No Kotlin change.

## Tests (written first)

| Test | Expected |
| --- | --- |
| T1 | The shared text is the message, a new line, then the exact Play link |
| T2 | Rate opens the store page and never calls `requestReview` |
| T3 | A plugin error in either call returns a failure and does not throw |
| T4 | All seven keys exist and are not empty in both `en.json` and `ar.json` |
| T5 | Tapping the share tile shares the message with the link |
| T6 | A failure shows the error message |
| T7 | The section is available on Android and not on Windows |
| T8 | A guest on a 360 x 640 screen can reach both tiles, in English and Arabic, at font scale 1.0 and 1.6 |

Then `flutter analyze` with 0 issues and all Dart tests.

## Device checks (nova 5T)

| Step | Description |
| --- | --- |
| D1 | Share, in Arabic and in English: the share sheet opens and the received message has the right text and link |
| D2 | Rate: the Play Store opens on Aura's page (with the tester account) |
| D3 | The section looks right in Arabic (RTL) and English, in light and dark |

### Results 2026-12-30 (run by Claude over adb, release APK from 5f5adbd, nova 5T, signed in)

| Step | Result |
| --- | --- |
| D1 | PASS up to the share sheet: right text and Play link in Arabic and English. The sheet cuts the end of the link; the exact link is covered by T1. Nothing was sent, so a received message was NOT checked |
| D2 | PASS: Google Play opened on Aura's page with the tester account |
| D3 | PASS: Arabic dark, Arabic light, English dark. English light NOT checked |

Seen during the run: while a prayer is untracked, the existing "Untracked Prayers" window opens on returning from the
share sheet or Google Play and takes the first tap. That is the normal resume check, not part of this change.

### Results p2, 2026-12-30 (run by Claude over adb, release APK from 67c4007, nova 5T, signed in, English, dark)

| Check | Result |
| --- | --- |
| Section in Profile, after Settings | PASS |
| Share and Rate from Profile | PASS: share sheet with the text and link; Google Play opened on the first tap |
| "Show all (+29)" | PASS |
| No crash in the log | PASS |
| Text with the streak image | NOT run: the button needs a streak above 0 |
| Text with the khatma image | NOT run: it needs a completed khatma |
| Guest view on a device | NOT run: signing out clears the phone's alarms, and the installed x64 emulator cannot run here. Covered by T8 |

## Rollback

Revert the PR. No stored data changes.

## Not in scope

- An in-app feedback form and sharing achievements, also suggested in the report.
- The comment in `rating_service.dart` says the automatic prompt also needs 3 prayer records; the code checks only the 7
  days.
