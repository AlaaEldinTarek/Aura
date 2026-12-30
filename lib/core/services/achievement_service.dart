import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/achievement.dart';
import '../models/prayer_record.dart';
import '../utils/prayer_achievement_rules.dart';
import 'prayer_tracking_service.dart';
import 'dhikr_service.dart';
import 'task_service.dart';
import 'wird_marker_service.dart';
import 'wird_service.dart';
import '../utils/firestore_read_log.dart';

export '../utils/prayer_achievement_rules.dart'
    show consistency80Qualifies, kConsistency80MinCompleted;

/// The Wird achievements the marker values qualify for. [khatmaCount] and
/// [pages] come from `WirdMarkerService.khatmaCountLocal` and `progressTotalLocal`.
/// Pure, so it is tested without Firebase (docs/designs/wird-marker.md item 22).
List<String> wirdAchievementIds({required int khatmaCount, required int pages}) {
  return [
    if (khatmaCount >= 1) 'wird_khatma',
    if (pages >= 100) 'wird_pages_100',
    if (pages >= 300) 'wird_pages_300',
  ];
}

/// The juz achievements a total qualifies for (docs/designs/mode-separation.md,
/// decisions H and J). The total is worked out each time as
/// `juzKhatmCount * 30 + checkedJuz`; nothing is stored. Pure, so it is tested
/// without Firebase.
List<String> wirdJuzAchievementIds({
  required int juzKhatmCount,
  required int checkedJuz,
}) {
  final khatmas = juzKhatmCount < 0 ? 0 : juzKhatmCount;
  final cards = checkedJuz < 0 ? 0 : checkedJuz;
  final total = khatmas * 30 + cards;
  return [
    if (total >= 5) 'wird_juz_5',
    if (total >= 15) 'wird_juz_15',
    if (khatmas >= 1) 'wird_juz_khatma',
  ];
}

/// The juz achievements the locally stored juz data qualifies for: the khatma
/// count and the checked cards, read from prefs (no network). Used by the Wird
/// block of [AchievementService.checkAndAward]. [wird] is for tests.
Future<List<String>> localWirdJuzAchievementIds({WirdService? wird}) async {
  final service = wird ?? WirdService.instance;
  return wirdJuzAchievementIds(
    juzKhatmCount: await service.getKhatmCount(),
    checkedJuz: (await service.getCompletedJuz()).length,
  );
}

/// How long the Juz -> Pages switch waits for the
/// juz achievement check before it gives up and empties the cards anyway
/// (decision L). See the M1 report for the reasoning.
const Duration kJuzSwitchCheckTimeout = Duration(seconds: 5);

/// The check-before-emptying step (decisions H, K, L). The caller captures
/// [juzKhatmCount] and [checkedJuz] first, calls this, and empties the cards
/// afterwards whatever the outcome: this never throws and never waits longer
/// than [timeout]. A guest returns at once (achievements are Firestore-backed).
/// Returns the ids awarded before the end of the wait.
///
/// [loadEarnedIds] and [award] are injected so the logic is tested without
/// Firebase; [AchievementService.checkJuzAchievements] wires the real ones.
Future<List<String>> awardJuzAchievementsBeforeEmptying({
  required String userId,
  required int juzKhatmCount,
  required int checkedJuz,
  required Future<Set<String>> Function() loadEarnedIds,
  required Future<void> Function(String id) award,
  Duration timeout = kJuzSwitchCheckTimeout,
}) async {
  if (userId == 'guest_user') return [];
  final awarded = <String>[];
  try {
    await () async {
      final ids = wirdJuzAchievementIds(
        juzKhatmCount: juzKhatmCount,
        checkedJuz: checkedJuz,
      );
      if (ids.isEmpty) return;
      final earned = await loadEarnedIds();
      for (final id in ids) {
        if (earned.contains(id)) continue;
        await award(id);
        awarded.add(id);
      }
    }()
        .timeout(timeout);
  } catch (e) {
    // TimeoutException (offline), or any store error: same as checkAndAward.
    debugPrint('❌ Error checking juz achievements: $e');
  }
  return List.of(awarded);
}

/// What happened, so only the achievements it can change are checked (F47g).
enum AchievementEvent { all, prayer, task, wird, dhikr }

/// The stored achievements of an account, replaced in tests.
abstract interface class AchievementCloud {
  /// `fromCache` is true when the server did not answer.
  Future<({List<Achievement> earned, bool fromCache})> load(String uid);

  /// When [id] was earned according to the server, or null. Throws offline.
  Future<DateTime?> earnedAt(String uid, String id);

  Future<void> save(String uid, String id, DateTime earnedAt);
}

class FirestoreAchievementCloud implements AchievementCloud {
  CollectionReference<Map<String, dynamic>> _achievements(String uid) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('achievements');

  @override
  Future<({List<Achievement> earned, bool fromCache})> load(String uid) async {
    final snapshot = await _achievements(uid).get();
    FirestoreReadLog.note('achievement.load', snapshot.docs.length);
    return (
      earned: [
        for (final doc in snapshot.docs)
          Achievement.earnedFromFirestore(
            doc.data()['id'] as String? ?? doc.id,
            DateTime.parse(doc.data()['earnedAt'] as String),
          ),
      ],
      fromCache: snapshot.metadata.isFromCache,
    );
  }

  @override
  Future<DateTime?> earnedAt(String uid, String id) async {
    final doc = await _achievements(uid)
        .doc(id)
        .get(const GetOptions(source: Source.server));
    FirestoreReadLog.note('achievement.earnedAt', 1);
    final value = doc.data()?['earnedAt'] as String?;
    return value == null ? null : DateTime.parse(value);
  }

  @override
  Future<void> save(String uid, String id, DateTime earnedAt) =>
      _achievements(uid)
          .doc(id)
          .set({'id': id, 'earnedAt': earnedAt.toIso8601String()});
}

/// What the checks read. The defaults are the real services.
class AchievementSources {
  const AchievementSources({
    this.prayersSince = _prayersSince,
    this.completedTasks = _completedTasks,
    this.dhikrSessions = _dhikrSessions,
    this.localIds = localAchievementIds,
  });

  final Future<List<PrayerRecord>> Function(String uid, DateTime from)
      prayersSince;
  final Future<int> Function(String uid) completedTasks;

  /// Sessions of the last 30 days.
  final Future<int> Function(String uid) dhikrSessions;
  final Future<Set<String>> Function() localIds;

  static Future<List<PrayerRecord>> _prayersSince(String uid, DateTime from) =>
      PrayerTrackingService.instance.recordsSince(uid, from);

  static Future<int> _completedTasks(String uid) async =>
      (await TaskService.instance.getStatistics(userId: uid)).completed;

  static Future<int> _dhikrSessions(String uid) =>
      DhikrService.instance.recentSessionCount(uid);
}

/// The task-streak and Wird achievements the data on this device qualifies for.
/// No network, so every check includes them.
Future<Set<String>> localAchievementIds() async {
  final prefs = await SharedPreferences.getInstance();
  final taskStreak = prefs.getInt('task_streak_count') ?? 0;
  final wirdStreak = prefs.getInt('wird_streak_count') ?? 0;
  return {
    if (taskStreak >= 7) 'task_streak_7',
    if (taskStreak >= 30) 'task_streak_30',
    if ((prefs.getInt('wird_total_days_completed') ?? 0) >= 1) 'wird_first',
    if (wirdStreak >= 7) 'wird_streak_7',
    if (wirdStreak >= 30) 'wird_streak_30',
    if (wirdStreak >= 100) 'wird_streak_100',
    ...wirdAchievementIds(
      khatmaCount: await WirdMarkerService.instance.khatmaCountLocal(),
      pages: await WirdMarkerService.instance.progressTotalLocal(),
    ),
    // Juz achievements: khatmas x 30 + checked cards (mode-separation, H, J).
    // A juz user earns them without switching modes.
    ...await localWirdJuzAchievementIds(),
  };
}

const _taskThresholds = {
  'first_task': 1,
  'tasks_10': 10,
  'tasks_25': 25,
  'tasks_50': 50,
  'tasks_100': 100,
};

const _dhikrThresholds = {
  'dhikr_first': 1,
  'dhikr_10': 10,
  'dhikr_50': 50,
  'dhikr_100': 100,
  'dhikr_200': 200,
};

/// Service for checking and awarding achievements.
/// Listen to [newAchievements] stream to show UI notifications on unlock.
class AchievementService {
  AchievementService._()
      : _cloud = FirestoreAchievementCloud(),
        _sources = const AchievementSources(),
        _now = DateTime.now;

  @visibleForTesting
  AchievementService.forTesting({
    required AchievementCloud cloud,
    required AchievementSources sources,
    DateTime Function()? now,
  })  : _cloud = cloud,
        _sources = sources,
        _now = now ?? DateTime.now;

  static final AchievementService _instance = AchievementService._();
  static AchievementService get instance => _instance;

  final AchievementCloud _cloud;
  final AchievementSources _sources;
  final DateTime Function() _now;

  // Stream emitting each achievement the moment it is earned
  final _controller = StreamController<Achievement>.broadcast();
  Stream<Achievement> get newAchievements => _controller.stream;

  /// One account's earned achievements, once the server has listed them.
  String? _earnedUid;
  Map<String, Achievement> _earned = {};

  /// Awards being written, so checks that overlap do not announce one twice.
  final _awarding = <(String, String)>{};

  /// Fires when a reload shows achievements earned on another device.
  final _reloaded = StreamController<void>.broadcast();
  Stream<void> get earnedListChanges => _reloaded.stream;

  /// Changes on sign-out, so work started before it neither fills the memory
  /// again nor announces the old account's achievements.
  int _generation = 0;

  /// Drops everything held for the account (sign-out, account deletion).
  void forgetAccount() {
    _generation++;
    _earnedUid = null;
    _earned = {};
  }

  Future<List<Achievement>> _loadEarned(String userId) async {
    final generation = _generation;
    final result = await _cloud.load(userId);
    if (!result.fromCache && generation == _generation) {
      final earned = {for (final a in result.earned) a.id: a};
      final changed = _earnedUid == userId && earned.length != _earned.length;
      _earnedUid = userId;
      _earned = earned;
      if (changed) _reloaded.add(null);
    }
    return result.earned;
  }

  /// Get all earned achievements for a user
  Future<List<Achievement>> getEarnedAchievements({required String userId}) async {
    if (userId == 'guest_user') return [];
    try {
      return await _loadEarned(userId);
    } catch (e) {
      debugPrint('❌ Error getting achievements: $e');
      return [];
    }
  }

  /// Juz achievement check for the Juz -> Pages switch, run on values captured
  /// before the cards are emptied. See [awardJuzAchievementsBeforeEmptying].
  Future<List<Achievement>> checkJuzAchievements({
    required String userId,
    required int juzKhatmCount,
    required int checkedJuz,
    Duration timeout = kJuzSwitchCheckTimeout,
  }) async {
    final newlyEarned = <Achievement>[];
    final now = _now();
    await awardJuzAchievementsBeforeEmptying(
      userId: userId,
      juzKhatmCount: juzKhatmCount,
      checkedJuz: checkedJuz,
      timeout: timeout,
      loadEarnedIds: () async =>
          {for (final a in await _loadEarned(userId)) a.id},
      award: (id) => _award(userId, id, now, newlyEarned),
    );
    return List.of(newlyEarned);
  }

  /// Check and award any newly earned achievements that [event] can change.
  /// Returns the list of newly earned achievements this call.
  ///
  /// [AchievementEvent.all] (opening Profile) checks every group.
  Future<List<Achievement>> checkAndAward({
    required String userId,
    AchievementEvent event = AchievementEvent.all,
  }) async {
    if (userId == 'guest_user') return [];
    FirestoreReadLog.start('checkAndAward');
    final newlyEarned = <Achievement>[];
    final all = event == AchievementEvent.all;
    final generation = _generation;

    try {
      final earnedIds = _earnedUid == userId
          ? _earned.keys.toSet()
          : {for (final a in await _loadEarned(userId)) a.id};
      final now = _now();

      /// Awards what [qualified] returns and is new. A group that cannot be
      /// read does not stop the others.
      Future<void> check(Future<Set<String>> Function() qualified) async {
        if (generation != _generation) return;
        try {
          for (final id in (await qualified()).difference(earnedIds)) {
            if (generation != _generation) return;
            await _award(userId, id, now, newlyEarned, askServer: true);
          }
        } catch (e) {
          debugPrint('❌ Error checking achievements: $e');
        }
      }

      if (all || event == AchievementEvent.prayer) {
        await check(() => _prayerAchievements(userId, earnedIds, now));
      }
      if (all || event == AchievementEvent.dhikr) {
        await check(() => _reached(
            _dhikrThresholds, earnedIds, () => _sources.dhikrSessions(userId)));
      }
      if (all || event == AchievementEvent.task) {
        await check(() => _reached(
            _taskThresholds, earnedIds, () => _sources.completedTasks(userId)));
      }
      await check(_sources.localIds);

      if (newlyEarned.isNotEmpty) {
        debugPrint('🏆 ${newlyEarned.length} new achievement(s) earned!');
      }
    } catch (e) {
      debugPrint('❌ Error checking achievements: $e');
    }

    return newlyEarned;
  }

  /// Reads only what an achievement that is not earned yet still needs.
  Future<Set<String>> _prayerAchievements(
      String userId, Set<String> earnedIds, DateTime now) async {
    // Another device may already be on tomorrow's date.
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    Future<List<PrayerRecord>> since(DateTime from) async => [
          for (final r in await _sources.prayersSince(userId, from))
            if (r.date.isBefore(tomorrow)) r,
        ];
    bool open(Set<String> ids) => !earnedIds.containsAll(ids);

    return {
      // First, so that the shorter lists below come from memory.
      if (open(kPrayerTotalAchievements))
        ...earnedTotalAchievements(
            await since(firstDayOf(kYearPrayerDays, now))),
      if (open(kPrayerStreakAchievements))
        ...earnedStreakAchievements(await loadCurrentPrayerStreak(since, now)),
      if (open(kRecentPrayerAchievements))
        ...earnedRecentAchievements(
            await since(firstDayOf(kRecentPrayerDays, now)), now),
    };
  }

  /// The ids whose threshold [count] reaches; reads nothing once all are earned.
  Future<Set<String>> _reached(Map<String, int> thresholds,
      Set<String> earnedIds, Future<int> Function() count) async {
    if (earnedIds.containsAll(thresholds.keys)) return {};
    final value = await count();
    return {
      for (final MapEntry(key: id, value: threshold) in thresholds.entries)
        if (value >= threshold) id,
    };
  }

  /// [askServer]: the earned list may be hours old, so first look whether
  /// another device already earned it. If the server does not answer, nothing is
  /// awarded; the next check tries again.
  Future<void> _award(
    String userId,
    String achievementId,
    DateTime earnedAt,
    List<Achievement> newlyEarned, {
    bool askServer = false,
  }) async {
    final key = (userId, achievementId);
    if (_earnedUid == userId && _earned.containsKey(achievementId)) return;
    if (!_awarding.add(key)) return;
    final generation = _generation;
    try {
      if (askServer) {
        final before = await _cloud.earnedAt(userId, achievementId);
        if (generation != _generation) return;
        if (before != null) {
          _remember(userId, _earnedAchievement(achievementId, before));
          _reloaded.add(null);
          return;
        }
      }
      await _cloud.save(userId, achievementId, earnedAt);
      if (generation != _generation) return;

      final earned = _earnedAchievement(achievementId, earnedAt);
      _remember(userId, earned);
      newlyEarned.add(earned);
      _controller.add(earned); // notify UI listeners
      debugPrint('🏆 Achievement earned: $achievementId');
    } catch (e) {
      debugPrint('❌ Error awarding achievement $achievementId: $e');
    } finally {
      _awarding.remove(key);
    }
  }

  void _remember(String userId, Achievement achievement) {
    if (_earnedUid == userId) _earned[achievement.id] = achievement;
  }

  Achievement _earnedAchievement(String id, DateTime earnedAt) {
    final def = AchievementDefinitions.all.firstWhere(
      (a) => a.id == id,
      orElse: () => Achievement(
        id: id,
        nameEn: id,
        nameAr: id,
        descriptionEn: '',
        descriptionAr: '',
        iconEmoji: '🏅',
        category: AchievementCategory.special,
        threshold: 0,
      ),
    );
    return Achievement(
      id: def.id,
      nameEn: def.nameEn,
      nameAr: def.nameAr,
      descriptionEn: def.descriptionEn,
      descriptionAr: def.descriptionAr,
      iconEmoji: def.iconEmoji,
      category: def.category,
      threshold: def.threshold,
      earnedAt: earnedAt,
    );
  }

  Future<int> getEarnedCount({required String userId}) async {
    if (_earnedUid == userId) return _earned.length;
    return (await getEarnedAchievements(userId: userId)).length;
  }
}
