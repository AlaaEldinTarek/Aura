# Fix: UI problems seen on the Samsung Galaxy A34 (A34-1, A34-2)

Status: APPROVED (owner 2026-12-01, "Use defaults, approve": both phases, decisions 1-3 = defaults) · Level C · branch `fix/a34-ui` from
`origin/main` (4319e2c; PR 191 still open) · no EGM review unless the owner asks (A34-1 touches
`PrayerForegroundService.kt`, an "edit carefully" file area, so a full EGM review is recommended for A34-1 only)

## Source
Owner report (2026-12-01): "so much UI not good" on the new phone. Observed on the device over adb screenshots:
Samsung SM-A346E, 1080x2340, Android 16, density override 420, font scale 1.08, Arabic UI, 3-button navigation bar,
release build 1.1.0+60 (branch `fix/f51q-rest`). Only the home screen and the notification shade were looked at.
Other screens, the adhan / azkar / daily-summary / task notifications and the light theme are NOT reviewed yet
(`UNKNOWN`). Findings are added here as they are found; each gets its own phase.

## A34-1: the collapsed prayer notification is clipped (VERIFIED on device)

### Problem
In the shade, the ongoing next-prayer notification (id 9999, channel `prayer_foreground_channel_v4`) shows only the top of
the card when collapsed: the header and the upper half of the prayer name ("الفجر" is cut through). Tapping the chevron
shows the whole card, which looks fine.

### Cause (UNVERIFIED, strong evidence)
`PrayerForegroundService.kt` passes the same `RemoteViews` to `setCustomContentView` and `setCustomBigContentView`
(lines 573-574, 641-642, 676-677, 704-705). The layout (`notification_large*.xml`, `notification_actions*.xml`) is about
100 dp tall (header 14 dp + divider + a 24 sp title + an 18 sp countdown row + padding). Android allows a collapsed custom
view about 64 dp, and One UI crops the rest. The card also draws its own header ("هالة - الصلاة القادمة" and a small icon)
under the system's app row, so the information is repeated.

### Fix (proposal)
- Add a compact collapsed layout (target 64 dp or less): prayer name above the countdown, as two short single-line rows
  (changed from "one row" during A34-1: the reminder texts are sentences and a single row would truncate them), with no header and no logo,
  in the same four variants as today (dark / light x LTR / RTL): `notification_collapsed*.xml`.
- Use it for `setCustomContentView` only. `setCustomBigContentView` keeps the current layouts (the expanded card looks
  right and keeps the Stop / Keep Vibration buttons).
- Apply it to every site that builds this notification (the four listed above), so adhan / silent-mode states look the same.
- Text sizes use `sp`; the title must still fit at font scale 1.3 on a 360 dp phone (check with the existing sizes first).
- Same view ids as the big layout (`notification_title`, `notification_time`, ...) so the existing code that fills the
  text keeps working; add new ids only if needed, and fill them in the same place.

### Not changed
Notification id 9999, the channel id, importance, flags, content intent, the vibration buttons and their broadcast intents,
the contents of `NativePrayerCalculator` and `PrayerAlarmReceiver.kt`. No prefs, no strings in the app's translation files
(the layouts already carry their own Arabic/English text, as today).

### Decisions for the owner
1. Collapsed card content: (a) name + countdown only (recommended), or (b) also the prayer time.
2. While the vibration buttons are shown: collapsed stays compact (recommended, buttons appear on expand), or buttons are
   visible collapsed too (not possible within about 64 dp).

## A34-2: the "untracked prayers" bottom sheet sits under the navigation bar (VERIFIED on device, cause UNVERIFIED)

### Problem
On open, the sheet ("صلوات لم تُسجَّل" / "Untracked Prayers") ends at the navigation bar. The "Later" button is flush
with, and partly behind, the 3-button navigation bar, so the tap target is partly covered.

### Cause (UNVERIFIED)
`MainActivity.kt:37` calls `enableEdgeToEdge()` and the app targets API 36, so the bar is transparent and the sheet draws
behind it. `_showUntrackedPrayersSheet` (`lib/features/main/main_wrapper_screen.dart`, from about line 509) calls
`showModalBottomSheet` with `isScrollControlled: true`, no `useSafeArea`, and a fixed `EdgeInsets.fromLTRB(20, 16, 20, 32)`;
nothing adds the bottom inset. 32 dp is less than the 3-button bar plus the button's own padding on this phone. The sheet
also has no scroll view: with five untracked prayers and a large font scale, the `Column` can overflow (`UNVERIFIED`).

### Fix (proposal)
- Add the bottom system inset (`MediaQuery.viewPaddingOf(context).bottom`) to the sheet's bottom padding, keeping today's
  32 dp as the minimum below the "Later" button.
- Wrap the content in a `SingleChildScrollView` inside a height limit so a long list scrolls instead of overflowing.
- Same colors, strings, row order, tap handling and auto-close as today. `_untrackedSheetOpen` and the F34f guards are
  untouched.
- To make it testable: move the sheet body to a public widget `UntrackedPrayersSheet`
  (`lib/features/main/untracked_prayers_sheet.dart`) with the same constructor data (list, callbacks). Commit 1 extracts it
  unchanged; commit 2 applies the fix (same pattern as F58's bottom bar).

### Not changed
Prefs, notification ids, Firestore paths, `_recordPrayerStatusFromNotification`, the check that decides when to show the
sheet. The sheet's strings are hard-coded in Dart (not `.tr()`), which breaks the "every UI string via `.tr()`" rule.
That is NOT fixed here (it needs new keys in `en.json` and `ar.json`); it is listed as a follow-up, decision 3.

### Decisions for the owner
3. Do the sheet's strings move to `.tr()` keys in this phase (adds keys to both translation files), or stay as follow-up?
   Default: follow-up, to keep A34-2 a pure layout fix.

## Tests
- A34-2 (widget, `test/features/main/untracked_prayers_sheet_test.dart`): with a simulated bottom inset of 48 dp, in LTR
  and RTL at 360 dp and at text scale 1.3, the "Later" button's bottom edge is at least 32 dp above the inset line, there is
  no overflow, and five rows scroll. Tapping a status button still removes that row and calls the callback once.
- A34-1: a Kotlin unit/source test is limited here (RemoteViews cannot be measured in a JVM test). Test only what is
  checkable: the new layouts exist in all four variants, use the same ids as the code fills, and
  `PrayerForegroundService` passes a different view to `setCustomContentView` than to `setCustomBigContentView`. The
  height itself is checked on the device.

## Verification
`flutter analyze` (no new issues), `flutter test`, `./gradlew :app:testDebugUnitTest`, a debug build per commit, then a
release build. Device checks are the owner's, on the A34 AND on the nova 5T (API 29, 360 dp):
- A34-1: collapsed card is fully readable in the shade and on the lock screen; the expanded card is unchanged; both
  languages; dark and light; with the Stop / Keep Vibration buttons shown.
- A34-2: sheet shows with the "Later" button fully above the navigation bar (3-button and gesture navigation), scrolls
  with several prayers, and recording a prayer still works.
Nothing is reported as passed unless it ran.

## File boundary
- A34-1: `android/app/src/main/kotlin/com/aura/hala/PrayerForegroundService.kt`, new
  `android/app/src/main/res/layout/notification_collapsed*.xml` (4 files), a Kotlin test file, `.project-docs/modules/notifications-native.md`.
- A34-2: `lib/features/main/main_wrapper_screen.dart`, new `lib/features/main/untracked_prayers_sheet.dart`, new test file,
  `lib/features/main/README.md`.
- Docs: `.project-docs/` (findings, STATE, log). No contract changes (ids, channels, prefs and extras stay).

## Commits (one branch, two phases)
1. A34-2: extract `UntrackedPrayersSheet` unchanged.
2. A34-2: apply the inset and scroll fix + tests.
3. A34-1: add the collapsed layouts (4 files) with the source test.
4. A34-1: use them in `PrayerForegroundService` for `setCustomContentView`.

## Open
- More A34 findings (other screens, other notifications) are added as separate phases once the owner has shown them.
