import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/daily_prayer_status_provider.dart';
import '../../core/providers/task_provider.dart' show currentUserIdProvider;
import '../../core/services/achievement_service.dart';
import '../../core/services/prayer_tracking_service.dart';
import '../../core/utils/firestore_read_log.dart';

/// The four numbers in the Profile prayer row.
typedef ProfileStats = ({
  int streak,
  double completionRate,
  int totalPrayers,
  int achievementCount,
});

/// Loads the numbers for a user id. Replaced in tests.
final profileStatsLoaderProvider =
    Provider<Future<ProfileStats> Function(String userId)>(
        (ref) => _loadProfileStats);

/// Loaded once per visit, and again when a prayer or an achievement changes.
/// Rebuilding the screen does not load it again (F47g).
final profileStatsProvider =
    FutureProvider.autoDispose<ProfileStats>((ref) async {
  ref.watch(dailyPrayerStatusProvider.select((s) => s.byDate));
  final achievements = AchievementService.instance;
  for (final changes in [
    achievements.newAchievements,
    achievements.earnedListChanges,
  ]) {
    final sub = changes.listen((_) => ref.invalidateSelf());
    ref.onDispose(sub.cancel);
  }
  return ref
      .watch(profileStatsLoaderProvider)(ref.watch(currentUserIdProvider));
});

Future<ProfileStats> _loadProfileStats(String userId) async {
  FirestoreReadLog.start('_loadProfileStats');
  try {
    final now = DateTime.now();
    final prayers = PrayerTrackingService.instance;
    final stats = await prayers.getStatistics(
      userId: userId,
      startDate: now.subtract(const Duration(days: 30)),
      endDate: now,
    );
    final streak = await prayers.calculateCurrentStreak(userId: userId);
    final achievements =
        await AchievementService.instance.getEarnedCount(userId: userId);

    // True completion rate = recorded completed / expected total (30 days × 5
    // prayers). Unrecorded prayers count as not completed so the % is honest.
    const expectedTotal = 30 * 5;
    return (
      streak: streak,
      completionRate: (stats.completedTotal / expectedTotal).clamp(0.0, 1.0),
      totalPrayers: stats.completedTotal,
      achievementCount: achievements,
    );
  } catch (e) {
    debugPrint('Profile: stats failed — $e');
    return (
      streak: 0,
      completionRate: 0.0,
      totalPrayers: 0,
      achievementCount: 0,
    );
  }
}
