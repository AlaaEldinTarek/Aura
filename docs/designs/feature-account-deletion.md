# Feature: delete account and privacy policy

- **Status:** The owner delegated the decisions and the work on 2026-12-30 ("do what you see as right"): p1 and p2 with
  the recommended options. Implemented on `feature/account-deletion`; device results are below
- **Date:** 2026-12-30
- **Level:** C for the code; this document is level A
- **Target:** 1.2.2+63, on closed testing before the production application

## Problem

VERIFIED in code at efbd984:

- Users can create an account, but nothing in the app deletes it. `AuthService.deleteAccount` has no caller, and it removes
  only the login: the Firestore data would stay, with no owner able to reach it.
- `lib/` has no privacy text or link.

Google Play is understood to require an in-app way to delete an account, a web link for the same request, and a privacy
policy in the store listing and inside the app. This is from general knowledge: the policy pages could not be read in full
on 2026-12-30, so the wording must be checked in Play Console before the production application.

Found after the draft: a policy has been public since May 2026 at
`https://alaaeldintarek.github.io/aura-adhans/privacy_policy.html` (repo `aura-adhans`). It promised "Profile → Delete
Account", which did not exist, and differed from the code: coordinates sent to OpenStreetMap were not mentioned, Quran
bookmarks were said to be in the cloud, advertising identifiers were said not to be collected (the merged manifest has
`AD_ID` from Firebase Analytics), and the silent mode was said to be off by default (it is on).

UNKNOWN: which URLs Play Console holds (Policy → App content).

## What Aura stores (VERIFIED in code; also the source for the policy text)

| Data | Where |
| --- | --- |
| Email, name, Google photo | Firebase Authentication |
| Tasks, prayer records, achievements, dhikr sessions, Wird data and marker, theme and language | Firestore, `users/{uid}` and the subcollections `tasks`, `prayer_records`, `achievements`, `dhikr_sessions`, `wird` |
| Copies of the above, Quran bookmarks, azkar streak, custom dhikr, location | The phone (Flutter prefs, native prefs, Firestore cache) |
| App usage events | Firebase Analytics (on by default; the app never sets a user id) |
| Coordinates, to find the city name | Sent to OpenStreetMap Nominatim, and to the phone's geocoder as a fallback |

No Firebase Storage use was found. The rules let a user delete only their own `users/{uid}` tree, so no server is needed.

## Design

### Delete account (Android and Windows)

A red "Delete account" tile, last in the Account section of Profile.

1. **Explain:** a dialog lists what is deleted and says it cannot be undone. Cancel is the default.
2. **Confirm identity:** password for email accounts, Google sign-in for Google accounts. A different Google account is
   refused. Firebase requires a recent login to delete an account; doing this first means nothing is lost if it fails.
3. **Delete the cloud data:** read each subcollection from the server, delete in batches, delete `users/{uid}`, then read
   again until nothing is left. Being offline stops here, before any deletion.
4. **Delete the login.**
5. **Clean the phone:** remove the personal keys, empty the widgets, then the existing `logoutCleanup()` (alarms and
   notifications) and go to Login with a success message.

The screen is blocked with a progress indicator during steps 3 to 5.

- **Failure in step 3 or 4:** the user stays signed in, sees that deletion did not finish, and can run it again. Every step
  can be repeated safely. Data removed before the failure is not restored.
- **Why data first:** after the login is gone, the rules no longer allow the data to be deleted.

### Privacy policy

A "Privacy policy" tile in the About section of Profile and under the guest login prompt. It opens the web page in the
browser.

### Web pages

The existing page is rewritten in Arabic and English to match the code, at the same address. Its section
`#delete-account` tells how to delete an account in the app, or by email without it; that address is the web link for
Play Console.

## Decisions (2026-12-30, delegated by the owner)

1. **Policy page:** keep the existing address and correct the text. No Firebase Hosting.
2. **Contact email:** the one already public on that page.
3. **Data on the phone after deletion:** personal data goes; device settings (language, theme, calculation method,
   location) stay.
4. **Guest data** made without an account (unassigned guest tasks, guest prayer records) stays.

## Texts

`delete_account_*` and `privacy_policy_title` in `en.json` and `ar.json`.

## Phases

| Phase | Work |
| --- | --- |
| P1 | Deletion, the policy tile, tests |
| P2 | The corrected web page |

## Files (P1)

- `lib/core/services/account_deletion.dart` (new): the ordered steps, with Firestore, Auth and cleanup passed in for tests
- `lib/core/services/auth_service.dart`: confirm identity; `deleteAccount` stays the last step
- `lib/features/profile/delete_account_dialog.dart` (new) and `profile_screen.dart`: the tile, dialogs, policy tile
- `lib/core/constants/app_constants.dart`: the policy URL
- `assets/translations/en.json` and `ar.json`
- `.project-docs/contracts/firestore-paths.md`, `modules/auth-sync.md` and the folder READMEs

No Kotlin change is expected: clearing the widgets and the native prayer status uses existing channel calls. No Firestore
schema, rules, prefs key, notification ID or channel change.

## Tests (written first)

| Test | Expected |
| --- | --- |
| T1 | Order: identity, cloud data, login, phone |
| T2 | Wrong password, cancelled Google sign-in or another Google account: nothing is deleted |
| T3 | Offline: nothing is deleted |
| T4 | All five subcollections and `users/{uid}` are deleted, also above 500 documents |
| T5 | A document written during the deletion is removed by the second read |
| T6 | Cloud failure: the login is not deleted and the phone is not cleaned |
| T7 | Login failure: an error is shown and a second run succeeds |
| T8 | Personal keys are removed; the keys kept by decisions 3 and 4 stay |
| T9 | Every subcollection in `contracts/firestore-paths.md` is in the deletion list, so a new one cannot be forgotten |
| T10 | The dialog fits 360 x 640 in both languages at font scale 1.6 |

## Device checks

Only with a **new test account**, never the owner's.

| Step | Description |
| --- | --- |
| D1 | Email account with a task, a prayer and a Wird marker: delete, then see in the Firebase console that the data and the user are gone |
| D2 | Google account: the same |
| D3 | Airplane mode: error, account and data still there |
| D4 | After deletion: Login screen, empty widgets, no Aura alarms; signing up again with the same email starts empty |
| D5 | The policy opens, signed in and as a guest |

### Results 2026-12-30 (run by Claude over adb, release APK, nova 5T, temporary phone user, test account)

| Check | Result |
| --- | --- |
| D1, email account | PASS: 456 documents in all five subcollections and `users/{uid}` before, 0 after (read through the Firestore API); signing in again is refused and the user no longer exists |
| Wrong password | PASS: message shown, all documents still there |
| D2, Google account | NOT run: needs a Google test account |
| D3, airplane mode | NOT run on a device; T3 covers it with a fake |
| D4 | Login screen shown: PASS. Widgets, alarms and signing up again: NOT checked. The success message was not seen in the screenshots |
| D5 | Guest: the tile opens the browser. The page itself was not seen on the phone (Chrome's first-run screen); it is live on the web |

## Known limits

- Another phone signed in to the same account can keep working for up to about an hour (the life of a Firebase login
  token) and could write data again. Removing that needs a server function; not proposed.
- Analytics events are not tied to the account by the app and are not deleted with it. The policy must say so.
- Firebase may keep backups for a limited time. The policy must say so without promising an exact number.

## Rollback

Revert the PR. Accounts already deleted cannot be restored.

## Not in scope

- What happens to local data on a normal logout (F59 decision stays as it is).
- The Data safety form is filled in by the owner in Play Console. It should match the table above, including location
  shared with OpenStreetMap and the advertising ID.
- `READ_MEDIA_AUDIO` is in the manifest, but no code that uses it was found. Removing it needs its own check.
- Removing `AD_ID` from the app, if the owner does not want it collected.
