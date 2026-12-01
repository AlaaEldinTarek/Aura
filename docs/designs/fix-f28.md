# Fix F28 — the Windows Profile screen shows a stale version

- **Status:** Option 1 chosen by the owner 2026-12-01 — awaiting "approve phase f28".
- **Date:** 2026-12-01
- **Level:** C for the code (needs this spec approved and "approve phase f28"); this document is level A
- **Branch:** `fix/f28` (to be created from `main`)
- **Platform:** Windows desktop only. Android is not touched (it already reads `PackageInfo`).
- **Source:** `reference/findings.md` F28 (owner decision: P6 cleanup, not fix track)
- **Line references:** based on `main` 9dbabc3 (2026-11-30)
- **Terminology:** F## = finding. Marks: VERIFIED (read in code), UNVERIFIED, UNKNOWN.

--------------------------------------------------------------------------------

## Problem (VERIFIED in code, 2026-12-01)

- Settings → About → Version on Windows shows `AppConstants.desktopVersion`
  (`lib/features/profile/profile_screen.dart:296-301`).
- That constant is `'1.0.3.71'` (`lib/core/constants/app_constants.dart:7`); `pubspec.yaml:116` has
  `msix_version: 1.0.3.114`. The comment on the constant says "keep desktopVersion in sync with msix_version"; the manual
  step was missed 43 builds ago.
- Android and other platforms read `PackageInfo.fromPlatform()` and show `version+build`
  (`profile_screen.dart:303-309`). Only the Windows branch uses the constant.
- Not run: the screen on a Windows build. This is read from source only.

## Why not read it at runtime

On Windows, `package_info_plus` reads the exe's version resource. Flutter fills that from `pubspec.yaml` `version:`
(`1.1.0+60`), not from `msix_version`, so the screen would show `1.1.0.60` instead of `1.0.3.x`. That is UNVERIFIED (not
run) and would change what the owner sees, so it is left out.

--------------------------------------------------------------------------------

## Options

| | Change | Cost |
| --- | --- | --- |
| **1 (recommended)** | Set `desktopVersion` to `'1.0.3.114'`; add one test that reads `pubspec.yaml` and fails if `msix_version` differs from the constant | One value, one test. The next MSIX bump must change the constant in the same commit, and the test makes a missed step fail instead of shipping |
| 2 | Set `desktopVersion` to `'1.0.3.114'` only | Smallest. The same drift will happen again at the next bump |

## Plan (Option 1)

One commit.

1. `lib/core/constants/app_constants.dart:7`: `'1.0.3.71'` → `'1.0.3.114'`.
2. `test/core/constants/desktop_version_test.dart` (new): read `pubspec.yaml`, take the `msix_version:` value, and expect it
   equal to `AppConstants.desktopVersion`.
3. `.project-docs/modules/desktop.md` (level A): add one line under "MSIX versioning": the constant and `msix_version` must
   change together; a test enforces it.

Not changed: any UI layout, strings, prefs, Android code.

## Tests

- **T1:** `AppConstants.desktopVersion` equals the `msix_version` line in `pubspec.yaml`. Fails on `main` today
  (`1.0.3.71` vs `1.0.3.114`) and passes after the fix.

## Device check

- **D1 (Windows, release or debug):** open Settings → About; Version reads `1.0.3.114`. NOT RUN. The owner can check it at
  the next Windows install.

## Decision for the owner

1. Option 1 (constant + drift test) or Option 2 (constant only)? **Answered 2026-12-01: Option 1.**
