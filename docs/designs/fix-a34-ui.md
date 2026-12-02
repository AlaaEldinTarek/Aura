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
- Add a compact collapsed layout (target 64 dp or less, built: about 56 dp). AMENDED by the owner on 2026-12-01 after seeing
  it on the A34: the collapsed card must also show the app name and both logos, like the expanded card. So it is two rows:
  a header row (small logo + "هالة - الصلاة القادمة") and a content row (prayer logo, prayer name, countdown). Name and
  countdown share one line; a long reminder sentence is cut with "…" when collapsed and shown in full when expanded. Earlier
  drafts had no header and no logo; that was decision 1 (default), now overridden.
  The system's own app name ("Aura - هالة") and big app icon are drawn by Android around the card; the collapsed card shows
  the icon but not the name, and an app cannot change that,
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

## Effect on the nova 5T (Android 10, 360 dp) and other phones
The owner asked (2026-12-01) whether these edits change the look made for the nova 5T. Answer, by phase:
- A34-2 (sheet): no change where there is no bottom inset (the test pins the 32 dp padding without a bar). With a bar or
  gesture inset it moves up by the inset. The list scrolls only if taller than 90% of the screen.
- A34-1 (collapsed notification): it DOES change the nova 5T's collapsed card, because the new layout is used on every
  Android version. How the old tall layout looked collapsed on Android 10 is `UNKNOWN` (not seen). Decision 4 below.
- A34-3 (RTL flag) and A34-4 (card color): written so the nova 5T look does not change (see their gates).

### Decision 4 (owner): who gets the compact collapsed card? DECIDED 2026-12-01: (b) Android 12+ only
(a) Every phone (simplest, one layout path), or (b) Android 12+ only (CHOSEN, built as `useCompactCollapsed(sdk)`) (`Build.VERSION.SDK_INT >= 31`), so
older phones such as the nova 5T keep exactly today's collapsed card. Default if the owner does not choose: (a), but the
owner must see it on the nova 5T before merge; if it looks worse there, switch to (b), a one-line gate in
`collapsedLayoutId` call sites.

## A34-3: the notification frame is drawn left-to-right in Arabic (VERIFIED on device, cause strong)

### Problem
With the phone set to Arabic, other apps' notifications mirror (logo on the right, expand arrow on the left). Aura's card has
the logo on the left and the arrow on the right.

### Cause
The manifest has no `android:supportsRtl="true"`; the installed package shows no RTL flag. Without it Android runs the app in
RTL-compatibility mode: it draws the system frame left-to-right and IGNORES every `android:layoutDirection` / `textDirection`
in the app's layouts. Consequence for any fix: the 12 `*_rtl.xml` notification layouts were hand-ordered for a left-to-right
render (their `layoutDirection="rtl"` is ignored today), and the 15 layouts without a direction would start to follow the
phone's language. Turning the flag on without care would mirror and break every native card, widget and activity.

### Fix (proposal, only if the owner wants the frame mirrored)
- Add `android:supportsRtl="true"` to `<application>`.
- In the same commit pin every layout in `res/layout/` (57 files) with `android:layoutDirection="ltr"` on its root, so the
  inside of each card, widget and native screen renders exactly as today. Only the system frame then mirrors.
  The `layoutDirection="rtl"` / `textDirection="rtl"` on the 12 RTL files change to `ltr` / are removed (they are ignored
  today, and must stay ignored).
- Programmatic views need a look: `AzkarFullScreenActivity.kt` sets `window.decorView.layoutDirection = RTL` (line 90) and
  LTR on two views (lines 215, 233), and `FocusModeService.kt` / `PostCheckPopupActivity.kt` add views in code. Under the flag
  these lines start to work, so each must be checked on a device (`UNKNOWN` until then).
- Test (source): every `res/layout/*.xml` root has `layoutDirection="ltr"`; the manifest has `supportsRtl="true"`.

### Risk and decision 5 (owner)
Blast radius is the whole native UI (about 57 layouts, 3 programmatic screens) for a cosmetic gain (logo side of the frame).
It also changes the nova 5T's native screens if anything is missed. Options: (a) do it with the pin and a full device pass on
BOTH phones (cost: high), or (b) skip it and accept the left-to-right frame. Recommended: (b) unless the owner wants it.

## A34-4: the system gray card around Aura's black layout (VERIFIED on device)

### Problem
On the A34 the custom view (own black background) sits inside the system's gray notification card, so there is a black box
in a gray frame. The frame is drawn by Android / One UI from Android 12; an app cannot recolor it (`setColor` is ignored).

### Fix (proposal, Android 12+ only)
- On API 31+, use layouts with NO background drawable and system text styles
  (`@android:style/TextAppearance.Material.Notification.Title` / `.Line2`) so the card's own color shows through and the text
  is readable in light and dark. The gold countdown (#F5B301) stays.
- On API 30 and below (nova 5T) keep today's layouts and black background: before Android 12 there is no system card around a
  custom view, so the black fill is the intended look there.
- The card then follows the PHONE's theme, not Aura's light/dark setting. Decision 6 below.
- Applies to the collapsed and expanded layouts of this notification only; the other notifications (azkar, daily summary,
  jumuah, post-check, task reminder) are not changed in this phase.

### Decision 6 (owner)
(a) Transparent on Android 12+ (card follows the phone's theme; recommended, simplest), or (b) keep the black box and only
shrink its margin to the gray frame (not possible with RemoteViews margins on every device; `UNKNOWN`).

### Tests and verification
Source test: the Android 12+ layouts under `res/layout-v31/` have no `android:background`; the default layouts keep theirs;
`collapsedLayoutId`-style picker returns v31 layouts only when `SDK_INT >= 31`. Device: A34 collapsed and expanded in light and
dark phone themes, AND the nova 5T unchanged.

## A34-5: the full-screen adhan buttons touch the navigation bar (VERIFIED on device, cause UNVERIFIED)

APPROVED by the owner on 2026-12-01 ("Approve A34-5", decision 7 = default (a)). Added at the owner's request after a test adhan on the A34 (SM-A346E, Android 16, 3-button bar).

### Problem
On `AdhanFullScreenActivity` ("الظهر" screen) the two buttons "إيقاف الاهتزاز" / "إبقاء الاهتزاز" end flush against the top of the
navigation bar: their bottom edge is at the bar's edge, with no gap. The "X" dismiss button at the top right also reaches into the
status-bar row beside the clock.

### Cause (UNVERIFIED, strong evidence)
The app targets API 36 and `MainActivity` calls `enableEdgeToEdge()`; on Android 15+ every activity is drawn behind the system
bars. `AdhanFullScreenActivity` never reads the system-bar insets (no `WindowInsets` handling in the file). In
`res/layout/activity_adhan_fullscreen.xml` the button row has `layout_marginBottom="48dp"` and the X button `layout_marginTop="16dp"`.
48 dp is about the height of the 3-button bar, so the row ends exactly at the bar. Same cause as A34-2.

### Fix (proposal)
- In `AdhanFullScreenActivity`, read the system-bar insets (`ViewCompat.setOnApplyWindowInsetsListener` on the root) and add the
  bottom inset to the button row's bottom margin and the top inset to the X button's top margin. The existing 48 dp / 16 dp stay as
  the minimum gaps. Nothing else in the layout or the adhan flow changes.
- Gate (decision 7): the insets are applied only on Android 15+ (`SDK_INT >= 35`), where the forced edge-to-edge makes them
  matter; below that the screen stays exactly as today, so the nova 5T (API 29) is not touched. The pure rule
  `adhanInsetsToApply(sdkInt, top, bottom)` returns (0, 0) below 35 and is unit-tested.
- NOT changed: how and when the activity launches (CLAUDE.md: `AdhanFullScreenActivity` must keep launching at azan time),
  its window flags, the audio, the two buttons' actions, notification ids and channels, prefs, log tags.

### Decision 7 (owner). APPROVED 2026-12-01: (a) Android 15+ only (owner: "Approve A34-5")
(a) Gate to Android 15+ (recommended, nova 5T unchanged), or (b) apply the insets on every Android version (one code path; on
API 29 the insets are likely already 0, but that is `UNKNOWN` until seen on the nova 5T).

### Not covered (UNVERIFIED, to look at on the A34, each its own phase if confirmed)
`AzkarFullScreenActivity` (built in code), `FocusModeActivity`, `PostCheckPopupActivity`: same edge-to-edge cause likely, not seen yet.

### Tests and verification
- Kotlin unit test for `adhanInsetsToApply` (API 29 and 34 give 0; API 35 and 36 pass the insets through).
- Source test: `activity_adhan_fullscreen.xml` still has the 48 dp and 16 dp margins; the activity registers an insets listener.
- Device (owner): fire the test adhan (Profile > version row x7 > Fire test adhan) on the A34: the buttons have a visible gap above the
  bar and the X clears the status bar; and on the nova 5T: the screen looks the same as before. The adhan still launches and plays.

### File boundary
`android/app/src/main/kotlin/com/aura/hala/AdhanFullScreenActivity.kt`, a Kotlin test file, a source test, `.project-docs/modules/notifications-native.md`.
No layout edit unless the listener needs view ids already present.
