import 'package:aura_app/core/models/achievement.dart';
import 'package:aura_app/core/models/prayer_record.dart';
import 'package:aura_app/core/services/achievement_service.dart';
import 'package:aura_app/core/utils/prayer_achievement_rules.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCloud implements AchievementCloud {
  final stored = <String, Map<String, DateTime>>{'u1': {}, 'u2': {}};
  var loads = 0;
  var fromCache = false;
  final saved = <String>[];

  @override
  Future<({List<Achievement> earned, bool fromCache})> load(String uid) async {
    loads++;
    return (
      earned: [
        for (final e in stored[uid]!.entries)
          Achievement.earnedFromFirestore(e.key, e.value),
      ],
      fromCache: fromCache,
    );
  }

  @override
  Future<DateTime?> earnedAt(String uid, String id) async => stored[uid]![id];

  @override
  Future<void> save(String uid, String id, DateTime earnedAt) async {
    await Future<void>.delayed(Duration.zero);
    stored[uid]![id] = earnedAt;
    saved.add('$uid/$id');
  }
}

void main() {
  final now = DateTime(2026, 12, 30, 21);
  late _FakeCloud cloud;
  late List<PrayerRecord> prayers;
  late List<DateTime> prayerReads;
  late int tasks;
  late int taskReads;
  late int dhikr;
  late int dhikrReads;
  late Set<String> local;
  late Object? prayerError;
  late AchievementService service;
  late List<String> announced;

  setUp(() {
    cloud = _FakeCloud();
    prayers = [];
    prayerReads = [];
    tasks = taskReads = dhikr = dhikrReads = 0;
    local = {};
    prayerError = null;
    announced = [];
    service = AchievementService.forTesting(
      cloud: cloud,
      now: () => now,
      sources: AchievementSources(
        prayersSince: (uid, from) async {
          prayerReads.add(from);
          if (prayerError != null) throw prayerError!;
          return prayers.where((r) => !r.date.isBefore(from)).toList();
        },
        completedTasks: (uid) async {
          taskReads++;
          return tasks;
        },
        dhikrSessions: (uid) async {
          dhikrReads++;
          return dhikr;
        },
        localIds: () async => local,
      ),
    );
    service.newAchievements.listen((a) => announced.add(a.id));
  });

  PrayerRecord prayer(int daysAgo, String name) {
    final date = DateTime(now.year, now.month, now.day - daysAgo);
    return PrayerRecord(
      id: '$name$daysAgo',
      userId: 'u1',
      prayerName: name,
      date: date,
      prayedAt: date,
    );
  }

  Future<Set<String>> check(AchievementEvent event, [String uid = 'u1']) async {
    final earned = await service.checkAndAward(userId: uid, event: event);
    return {for (final a in earned) a.id};
  }

  test('a prayer checks prayers only, and announces each one once', () async {
    prayers = [prayer(0, 'Fajr')];
    tasks = 5;
    dhikr = 5;

    expect(await check(AchievementEvent.prayer), {'first_prayer'});
    expect(await check(AchievementEvent.prayer), isEmpty);
    expect((taskReads, dhikrReads), (0, 0));
    expect(cloud.loads, 1, reason: 'the earned list is kept');
    expect(announced, ['first_prayer']);
  });

  test('T6: a task or Wird event reads no prayers', () async {
    tasks = 10;
    local = {'wird_first'};

    expect(await check(AchievementEvent.wird), {'wird_first'});
    expect((prayerReads.length, taskReads, dhikrReads), (0, 0, 0));

    expect(await check(AchievementEvent.task), {'first_task', 'tasks_10'});
    expect((prayerReads.length, taskReads, dhikrReads), (0, 1, 0));

    dhikr = 1;
    expect(await check(AchievementEvent.dhikr), {'dhikr_first'});
    expect((prayerReads.length, taskReads, dhikrReads), (0, 1, 1));
  });

  test('T5: the 365-day list is not loaded once the totals are earned',
      () async {
    final year = firstDayOf(kYearPrayerDays, now);
    await check(AchievementEvent.prayer);
    expect(prayerReads, contains(year));

    prayerReads.clear();
    for (final id in kPrayerTotalAchievements) {
      cloud.stored['u2']![id] = now;
    }
    await check(AchievementEvent.prayer, 'u2');
    expect(prayerReads, isNotEmpty);
    expect(prayerReads, isNot(contains(year)));
  });

  test('nothing is read once a whole group is earned', () async {
    for (final id in {
      ...kPrayerTotalAchievements,
      ...kPrayerStreakAchievements,
      ...kRecentPrayerAchievements,
      'first_task', 'tasks_10', 'tasks_25', 'tasks_50', 'tasks_100', //
      'dhikr_first', 'dhikr_10', 'dhikr_50', 'dhikr_100', 'dhikr_200',
    }) {
      cloud.stored['u1']![id] = now;
    }
    await check(AchievementEvent.all);
    expect((prayerReads.length, taskReads, dhikrReads), (0, 0, 0));
  });

  test('the full check runs once per account; local data every time', () async {
    await check(AchievementEvent.all);
    final reads = prayerReads.length;
    expect((taskReads, dhikrReads), (1, 1));

    local = {'wird_streak_7'};
    expect(await check(AchievementEvent.all), {'wird_streak_7'});
    expect((prayerReads.length, taskReads, dhikrReads), (reads, 1, 1));

    await check(AchievementEvent.all, 'u2');
    expect((taskReads, dhikrReads), (2, 2));
  });

  test('T9: a group that failed is tried again, the others still count',
      () async {
    prayers = [prayer(0, 'Fajr')];
    tasks = 1;
    prayerError = Exception('unavailable');
    expect(await check(AchievementEvent.all), {'first_task'});

    prayerError = null;
    expect(await check(AchievementEvent.all), {'first_prayer'});
  });

  test('T8: earned meanwhile on another phone: kept, not announced', () async {
    await check(AchievementEvent.prayer);
    final earlier = DateTime(2026, 12, 29);
    cloud.stored['u1']!['first_prayer'] = earlier;
    prayers = [prayer(0, 'Fajr')];

    expect(await check(AchievementEvent.prayer), isEmpty);
    expect(announced, isEmpty);
    expect(cloud.saved, isEmpty);
    expect(cloud.stored['u1']!['first_prayer'], earlier);
    expect(await service.getEarnedCount(userId: 'u1'), 1);
  });

  test('two checks at the same time award once', () async {
    prayers = [prayer(0, 'Fajr')];
    await Future.wait([
      check(AchievementEvent.prayer),
      check(AchievementEvent.prayer),
    ]);
    expect(cloud.saved, ['u1/first_prayer']);
    await Future<void>.delayed(Duration.zero);
    expect(announced, ['first_prayer']);
  });

  test('T7: sign-out and another account start clean', () async {
    cloud.stored['u1']!['first_prayer'] = now;
    await check(AchievementEvent.prayer);
    expect(await service.getEarnedCount(userId: 'u1'), 1);
    expect(await service.getEarnedCount(userId: 'u2'), 0);

    final loads = cloud.loads;
    service.forgetAccount();
    await check(AchievementEvent.prayer);
    expect(cloud.loads, loads + 1);
  });

  test('an offline earned list is not kept', () async {
    cloud.fromCache = true;
    await check(AchievementEvent.prayer);
    cloud.fromCache = false;
    cloud.stored['u1']!['first_prayer'] = now;
    expect(await service.getEarnedCount(userId: 'u1'), 1);
  });

  test('a guest has no achievements and reads nothing', () async {
    expect(await check(AchievementEvent.all, 'guest_user'), isEmpty);
    expect((cloud.loads, prayerReads.length), (0, 0));
  });
}
