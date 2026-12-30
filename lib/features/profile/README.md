# Profile Feature

## Overview
One screen, `profile_screen.dart`: the Profile tab of the main shell. Signed-out users (including guests) see a
login prompt; signed-in users see a header, prayer and task stat cards, account actions, app-mode switch,
achievement badges, links to Settings / App Tour, version info, the guest-task sync card and Logout. It owns no data;
it reads and writes through auth, preference, task, achievement and prayer-tracking providers/services
([providers](../../core/providers/README.md), [services](../../core/services/README.md)). Cross-folder view:
`.project-docs/modules/auth-sync.md`. Behavior-preserving rule: no UI or logic change without an approved spec.

## Interface
| File | Public symbols / entry points |
| --- | --- |
| `profile_screen.dart` | `ProfileScreen()` (no params, `ConsumerWidget`). Private: `_ProfileStatCard`, `_AppModeTiles`, `_AchievementsBadgeGrid` (+ state) |
| `support_aura_section.dart` | `SupportAuraSection()`: share the Play link, open the store page (`AppSupportService`); Android only (`isAvailable`), shown to signed-in users and on the login prompt; a failure shows an `AuraAlert`. `PrivacyPolicyTile()`: every platform, About section and login prompt |
| `delete_account_dialog.dart` | `showDeleteAccount(context)`: explain, confirm identity, delete, then `/login`; `DeleteAccountDialog` |

- Watches: `authStateProvider` (`authStateChanges`), `themeModeProvider`, `appModeProvider`, `taskStatisticsProvider`,
  `guestMigrationProvider`.
- Navigation out: `/login` (root navigator: `pushReplacementNamed` from the login prompt, `pushNamedAndRemoveUntil`
  after logout), `/settings`, `/achievements`.
- App Tour sets `tabNavigationProvider = 0` and `showTutorialProvider = true` (Home runs the tutorial).

## Invariants
- **Auth gate**: `user == null` → login prompt (guests too); loading → shimmer skeleton; error →
  `error_loading_profile`.
- **App mode**: prayer stats hidden in `tasksOnly`, task stats hidden in `prayerOnly` (and when `stats.total == 0`);
  badge grid filters categories the same way as the Achievements screen. `_AppModeTiles` writes
  `appModeProvider.setMode` on tap.
- **Prayer stats** (`_loadProfileStats`, last 30 days): `totalPrayers = completedOnTime + completedLate`;
  completion = `totalPrayers / 150` (30 days × 5, unrecorded = not prayed), shown as `--` when 0; streak from
  `PrayerTrackingService.calculateCurrentStreak`; badge count from `AchievementService.getEarnedCount`. Any error →
  all zeros. `profileStatsProvider` (`profile_stats.dart`) loads them once per visit and after a prayer or achievement changes.
- **Badges**: `_AchievementsBadgeGrid.initState` runs `checkAndAward` then `getEarnedAchievements` (once per
  mount); collapsed view shows a fixed number, "Show all" expands, tap → `/achievements`.
- **Account**: edit name → `user.updateDisplayName`; change password → `updatePassword` if length ≥ 6. Errors are
  shown raw (`'Error: $e'`). Both tiles show for every provider (Google too).
- **Delete account**: nothing is deleted before the identity is confirmed, nor after Cancel. The dialog cannot be closed
  while deleting. After success the Wird, azkar, Quran and prayer-status providers are invalidated, because they keep the
  deleted data in memory (`docs/designs/feature-account-deletion.md`).
- **App Tour** resets all eight tutorial flags (`setTutorialCompleted(false)`, `setTutorial*Seen(false)`).
- **Version**: Windows shows `AppConstants.desktopVersion` (findings F28); other platforms `PackageInfo`
  `version+buildNumber`.
- **Guest sync card**: shown while `guestMigrationProvider.isPending` (unassigned or pending tasks); "Sync tasks" →
  `accept(offer)`, success alert only after server confirmation (failure offers Retry) (`guest_sync_card.dart`).
- **Logout** (F47f): confirm dialog → `authServiceProvider.signOut()` in `try` (Firebase + Google; throws if either
  fails, logged `❌ [AUTH] signOut failed`). Afterwards, if `currentUser == null` → root
  `pushNamedAndRemoveUntil('/login')` (shell cleared); still signed in → stay. Prefs and local data are kept (F59).
- **Numbers** mostly via `NumberFormatter`; exceptions in findings F47. Strings mostly inline EN/AR; `profile`,
  `login*`, `logout*`, `guest_sync_*`, `error_loading_profile` are `.tr()` keys.

## Side Effects
- Firebase Auth: `updateDisplayName`, `updatePassword`, `signOut`.
- Firestore: reads via `PrayerTrackingService` / `AchievementService` / task providers; **writes** achievements via
  `checkAndAward` each time the badge grid mounts; guest task upload via `accept()`.
- SharedPreferences: tutorial flags (App Tour), `app_mode`, `guest_tasks` (through the provider).
- Share sheet: `captureAndShare` of a `ShareCard` image (prayer streak) with the app text and Play link; the app link alone
  from `SupportAuraSection`, which also opens Google Play.

## Verification
- Run: `flutter test` (no tests for this folder). Device: S20 (guest → account migration), S21 (Arabic).
  Known issues: findings F47.
