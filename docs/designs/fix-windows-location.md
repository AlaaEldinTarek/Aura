# Fix Windows location — prayer times use Mecca unless a city is picked by hand

- **Status:** Option 1 accepted by the owner 2026-12-01 — awaiting "approve phase windows-location".
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and "approve phase windows-location"); this document is level A
- **Branch:** `fix/windows-location` (to be created from `main`)
- **Platform:** Windows desktop (macOS/Linux share the code path, not tested). Android is not touched.
- **Source:** finding 1 of "Findings from the A2 run" in `docs/designs/desktop-single-adhan-popup.md` (2026-11-16)
- **Line references:** based on `main` 9dbabc3 (2026-11-30)
- **Terminology:** F## = finding, W## = device check. Marks: VERIFIED (read in code or log), REPORTED (told by the owner), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## Problem

On Windows, unless the user picks a city by hand, the app calculates prayer times for **Mecca**. In Riyadh the times
are 22 to 33 minutes early (computed with the app's `adhan` package, Muslim World League, Shafi; A2 run). The user is
not told: the Prayer screen simply shows a city name, and the dialog's "Auto-detect" button also returns Mecca.

Prayer times are the core of the app, so a silent wrong location on desktop is a correctness bug, not a polish item.

--------------------------------------------------------------------------------

## Diagnosis (read-only, static)

All from the source at the line references above. No Windows run was done for this spec.

1. **`getBestLocation()` on desktop** (`lib/core/services/location_service.dart:173-192`): manual location first, then
   a cached desktop location (age at most 24 h, keys `desktop_ip_*`), then a hard-coded Mecca (21.4225, 39.8262, city
   "Mecca"). VERIFIED.
2. **Nothing ever writes the cache.** `_updateIpLocationInBackground()` (`:131-139`) is the only caller of
   `_saveDesktopLocation` (`:122`) and has no caller (VERIFIED by search in `lib/`). `_getIpLocation()` (`:142-170`,
   `https://ipapi.co/json/` through `dio`) is only called from that dead function. So the cache is never filled and the IP
   lookup never runs: the answer is always manual or Mecca.
3. **History (VERIFIED with `git log -S`):** commit c6d3b39 (2026-05-19) replaced an awaited `_getIpLocation()` call
   in `getBestLocation()` with the cache lookup + Mecca default, and added the background helper in the same commit
   with no caller. The code comment says the cache avoids an HTTP request on every start, and "user can set actual
   location in Settings". Whether dropping the call was intentional: UNKNOWN (the commit message does not say).
4. **"Auto-detect" in `desktop_location_dialog.dart:113-157`** clears the manual location, calls `getBestLocation()`,
   and shows the result as "detected". On Windows that is Mecca, and the call does not throw, so the dialog presents
   Mecca as a successful detection; saving it stores Mecca as a manual location. VERIFIED in code; not run.
5. **Other callers of `getBestLocation()`:** `prayer_times_provider.dart:128` (every prayer calculation) and
   `qibla_screen.dart:82` (Android only in practice, since F48c). VERIFIED.
6. **The only way out today** is the location tile on the Prayer screen (`prayer_screen.dart:618-619`, desktop only) →
   dialog → city search (`GeocodingService`, online) → Save, which writes `manual_latitude/longitude/city_name`.
   VERIFIED in code; the A2 run's saved prefs had no location key (REPORTED/VERIFIED in the A2 notes).
7. **A Windows location plugin is installed:** `geolocator_windows` is in `pubspec.lock`, but `getCurrentPosition()` is
   used only on the mobile path (`location_service.dart:194-252`). Whether it works on this PC (location privacy
   setting, hardware, ARM64): UNVERIFIED.

--------------------------------------------------------------------------------

## Options

### Option 1 (recommended): wire the IP lookup properly, and make Auto-detect honest

`getBestLocation()` on desktop becomes: manual → fresh cache (24 h) → IP lookup (`_getIpLocation`, hard limit 5 s) →
save to cache → stale cache (any age) → Mecca as the very last resort. When a stale cache exists, return it at once and
refresh the cache in the background (no startup delay). Only a first run, or an expired cache with no stored value,
waits for the lookup.

The dialog's "Auto-detect" calls a new `LocationService.detectDesktopLocation()` that returns the IP result or `null`,
never Mecca. On `null` the dialog shows the existing error `location_detect_failed` and the old manual location stays
untouched (no clear-then-restore dance).

- Accuracy: city level; wrong behind a VPN or a mobile network that exits elsewhere.
- Privacy: the PC's IP address is sent to `ipapi.co` (a third party), at most once per 24 h.
- Offline: falls back to the stale cache, then Mecca, as today.

### Option 2: Windows Location Service first, IP second

Same as Option 1 but `Geolocator.getCurrentPosition` (via `geolocator_windows`) is tried before the IP lookup.
More accurate on laptops with Wi-Fi positioning; needs the Windows "Location" privacy setting on, may show a prompt,
and is UNVERIFIED on this PC. More code, more failure modes (permission denied, service off).

### Option 3: no automatic detection; ask once

On the first desktop start with no manual location, open the existing city dialog instead of silently using Mecca.
No third-party call, but it is a visible UI change and the first start is blocked on user input.

--------------------------------------------------------------------------------

## Fix (Option 1, one commit per concern)

### Commit 1 — location chooser and IP wiring (`location_service.dart`)

- A small pure function, unit-testable without the network:

  ```dart
  @visibleForTesting
  LocationData chooseDesktopLocation({
    LocationData? manual,
    LocationData? fresh,      // cache, age <= 24 h
    LocationData? detected,   // IP lookup result
    LocationData? stale,      // cache, any age
  }) => manual ?? fresh ?? detected ?? stale ?? _meccaDefault;
  ```
- `getBestLocation()` desktop branch uses it. The IP lookup is skipped when `manual` or `fresh` exists. When only
  `stale` exists it is returned immediately and `_updateIpLocationInBackground()` refreshes the cache (the existing
  helper gets its caller). The `_isDesktop` guard stays, so Android and iOS paths are unchanged.
- `_getIpLocation()` keeps `dio` (the project switched to it on purpose, commit 4f3483d) with a 5 s total timeout.
- New `detectDesktopLocation()`: IP lookup only; on success saves the cache and returns the result; on failure returns
  `null`.
- `getCachedDesktopLocation` gets a `maxAge` parameter (24 h for "fresh", unlimited for "stale"); keys `desktop_ip_*`
  are unchanged.

### Commit 2 — Auto-detect (`desktop_location_dialog.dart`)

`_autoDetect` calls `detectDesktopLocation()`; `null` → `_error = 'location_detect_failed'.tr()`; the manual location
is not cleared. No new string (the key exists in `en.json` and `ar.json`, VERIFIED).

### Not changed

Manual location keys, Android GPS path, calculation, notifications, contracts, Firestore. No new prefs key (the
`desktop_ip_*` keys already exist in code but are missing from the contract file).

--------------------------------------------------------------------------------

## Files

- `lib/core/services/location_service.dart` (commit 1)
- `lib/core/widgets/desktop_location_dialog.dart` (commit 2)
- new `test/core/services/desktop_location_test.dart`
- docs after the code: `.project-docs/modules/desktop.md`, `lib/core/services/README.md`, `contracts/prefs-keys.md` (the
  `desktop_ip_*` keys are not listed there, VERIFIED by search; add them)

## Tests (written first)

- T1-T5 on `chooseDesktopLocation`: manual wins over everything; fresh wins over detected; detected wins over stale;
  stale wins over Mecca; nothing → Mecca.
- T6 (source text): `getBestLocation` desktop branch contains the IP/cached chain and the Mecca default is only reached
  last; `_updateIpLocationInBackground` has a caller.
- T7 (source text): `_autoDetect` no longer calls `getBestLocation` or `clearManualLocation`.
- `flutter analyze`, `flutter test` (pass/fail and error lines only).

## Verification and device checks (owner-observed, Windows)

- Build both targets: `flutter build windows --release` (NuGet note in memory) and the Android release APK. Not run
  until approved.
- W1: clear the location prefs (no manual, no cache), start the app online: log shows the IP lookup and a city; the
  Prayer screen shows that city; times differ from Mecca by the expected amount.
- W2: restart within 24 h: log shows "Using saved desktop location", no network call.
- W3: offline start with a stale cache: stale city used, no delay; offline with no cache at all: Mecca, as today.
- W4: dialog "Auto-detect" online: fills the detected city; offline: shows the error and keeps the old manual city.
- W5: a manual city still wins over everything.
- W6: Android: prayer times and location unchanged (APK build + one launch).

All of W1-W6 NOT RUN.

--------------------------------------------------------------------------------

## Risks

- **Third-party service.** ipapi.co is outside the project's control; its availability, rate limits (free tier:
  UNVERIFIED, from memory about 1000 requests/day) and terms are not checked. One request per 24 h per PC is far
  below that.
- **Wrong city behind a VPN** silently moves prayer times. The city name stays visible on the Prayer screen and the
  manual pick always wins; no warning is shown.
- **Startup delay** only on a first run or with no cache at all, at most 5 s on a path that today returns at once.
- **Cache from a trip** stays for 24 h (then refreshed). A traveller sees the new city after at most a day or after
  pressing Auto-detect.
- Whether `prayerTimesProvider` recalculates when the cached location changes after the first calculation of the day:
  UNVERIFIED (the dialog invalidates the provider on save; the background refresh does not). Under Option 1 the
  refresh only runs next to a stale cache, so a changed city applies on the next calculation or restart.

--------------------------------------------------------------------------------

## Decisions (owner)

**Answered 2026-12-01: "Accept Option 1"**, offered together with the recommended defaults. Recorded as: (1) Option 1;
(3) sending the IP address to ipapi.co once per 24 h accepted; (4) wait up to 5 s only when there is no cache at all;
(5) no warning in this fix, a possible follow-up. (2) was not answered separately; the history of c6d3b39 stays UNKNOWN.

1. **Which option?** Recommended: Option 1.
2. **Was dropping the IP lookup in c6d3b39 intentional?** The history does not say (UNKNOWN). If it was (for example
   privacy), Option 3 is the alternative.
3. **Is sending the IP address to ipapi.co acceptable** (once per 24 h), or should the project use another provider or
   none?
4. **Startup rule:** wait up to 5 s when there is no cache at all (recommended), or never wait (Mecca first, correct
   city on the next start)?
5. **Warn when the location is the Mecca default?** Not in this fix (a UI change); noted as a possible follow-up.
