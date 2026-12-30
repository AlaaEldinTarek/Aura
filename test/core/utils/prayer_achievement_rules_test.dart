import 'dart:math';

import 'package:aura_app/core/models/prayer_record.dart';
import 'package:aura_app/core/utils/prayer_achievement_rules.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 30, 21);

PrayerRecord _record(int daysAgo, String prayer,
    [PrayerStatus status = PrayerStatus.onTime, String suffix = '']) {
  final date = DateTime(_now.year, _now.month, _now.day - daysAgo);
  return PrayerRecord(
    id: '${prayer}_$date$suffix',
    userId: 'u1',
    prayerName: prayer,
    date: date,
    prayedAt: date,
    status: status,
  );
}

/// [days] complete days ending [endsDaysAgo] days ago.
List<PrayerRecord> _completeDays(int days, {int endsDaysAgo = 0}) => [
      for (var d = endsDaysAgo; d < endsDaysAgo + days; d++)
        for (final p in kPrayerNames) _record(d, p),
    ];

Set<String> _recent(List<PrayerRecord> records) => earnedRecentAchievements(
    records.where((r) => !r.date.isBefore(firstDayOf(kRecentPrayerDays, _now))),
    _now);

// ── The rules as they were before F47g, for comparison ──────────────────────

int _oldStreak(List<PrayerRecord> records) {
  final Map<String, Set<String>> prayersByDay = {};
  for (final record in records) {
    if (record.status != PrayerStatus.onTime &&
        record.status != PrayerStatus.late) {
      continue;
    }
    final dayKey =
        '${record.date.year}-${record.date.month}-${record.date.day}';
    prayersByDay.putIfAbsent(dayKey, () => {}).add(record.prayerName);
  }
  int streak = 0;
  final today = DateTime(_now.year, _now.month, _now.day);
  DateTime checkDate = today;
  while (true) {
    final dayKey = '${checkDate.year}-${checkDate.month}-${checkDate.day}';
    if ((prayersByDay[dayKey]?.length ?? 0) >= 5) {
      streak++;
      checkDate = DateTime(checkDate.year, checkDate.month, checkDate.day - 1);
    } else {
      if (checkDate == today) {
        checkDate =
            DateTime(checkDate.year, checkDate.month, checkDate.day - 1);
        continue;
      }
      break;
    }
    if (streak > 365) break;
  }
  return streak;
}

({int onTime, int late, int missed}) _oldStatistics(List<PrayerRecord> all) {
  final Map<String, Map<String, PrayerStatus>> deduped = {};
  for (final r in all) {
    deduped.putIfAbsent(r.date.toIso8601String(), () => {})[r.prayerName] =
        r.status;
  }
  var onTime = 0, late = 0, missed = 0;
  for (final s in deduped.values.expand((d) => d.values)) {
    if (s == PrayerStatus.onTime) {
      onTime++;
    } else if (s == PrayerStatus.late) {
      late++;
    } else {
      missed++;
    }
  }
  return (onTime: onTime, late: late, missed: missed);
}

bool _oldPrayerDays(List<PrayerRecord> records, String prayer, int days) {
  for (var i = 0; i < days; i++) {
    final day = DateTime(_now.year, _now.month, _now.day - i);
    if (!records.any((r) =>
        r.prayerName == prayer &&
        r.status == PrayerStatus.onTime &&
        r.date == day)) {
      return false;
    }
  }
  return true;
}

void main() {
  test('T1: same results as the old rules on 300 random histories', () {
    final random = Random(47);
    for (var run = 0; run < 300; run++) {
      final days = 1 + random.nextInt(run.isEven ? 60 : 370);
      final reliable = random.nextDouble();
      final records = [
        for (var d = days - 1; d >= 0; d--)
          for (final p in kPrayerNames)
            if (random.nextDouble() < 0.6 + reliable * 0.4) ...[
              _record(
                  d,
                  p,
                  random.nextDouble() < reliable
                      ? PrayerStatus.onTime
                      : PrayerStatus.values[random.nextInt(4)]),
              // Old accounts hold duplicates of the same prayer and day.
              if (random.nextInt(20) == 0)
                _record(d, p, PrayerStatus.values[random.nextInt(4)], '_old'),
            ],
      ];
      final recentRecords = records
          .where((r) => !r.date.isBefore(firstDayOf(kRecentPrayerDays, _now)))
          .toList();

      final year = _oldStatistics(records
          .where((r) => !r.date.isBefore(firstDayOf(kYearPrayerDays, _now)))
          .toList());
      final stats = prayerStatistics(
          records.where((r) => !r.date.isBefore(firstDayOf(366, _now))));
      expect((stats.completedOnTime, stats.completedLate, stats.missed),
          (year.onTime, year.late, year.missed));
      expect(currentPrayerStreak(records, _now), _oldStreak(records));

      final month = _oldStatistics(recentRecords);
      final completed = month.onTime + month.late;
      final total = completed + month.missed;
      final todays = {
        for (final r in records)
          if (r.date == DateTime(2026, 12, 30)) r.prayerName: r.status,
      };
      final earned = _recent(records);
      expect(
          earned.contains('consistency_80'),
          consistency80Qualifies(
              completionRate: total > 0 ? completed / total : 0,
              completedPrayers: completed));
      expect(earned.contains('early_bird'), _oldPrayerDays(records, 'Fajr', 7));
      expect(
          earned.contains('night_prayer'), _oldPrayerDays(records, 'Isha', 7));
      expect(earned.contains('fajr_streak_30'),
          _oldPrayerDays(records, 'Fajr', 30));
      expect(earned.contains('isha_streak_30'),
          _oldPrayerDays(records, 'Isha', 30));
      expect(earned.contains('perfect_day'),
          DailyPrayerSummary(date: _now, prayers: todays).isComplete);
    }
  });

  test('T1: totals are earned exactly at their limit', () {
    List<PrayerRecord> prayers(int count, [PrayerStatus? status]) => [
          for (var i = 0; i < count; i++)
            _record(i ~/ 5, kPrayerNames[i % 5], status ?? PrayerStatus.late),
        ];
    expect(earnedTotalAchievements([]), isEmpty);
    expect(earnedTotalAchievements(prayers(1)), {'first_prayer'});
    expect(earnedTotalAchievements(prayers(99)), {'first_prayer'});
    expect(
        earnedTotalAchievements(prayers(100)), {'first_prayer', 'prayers_100'});
    expect(
        earnedTotalAchievements(prayers(499)), isNot(contains('prayers_500')));
    expect(earnedTotalAchievements(prayers(500)), contains('prayers_500'));
    expect(earnedTotalAchievements(prayers(49, PrayerStatus.onTime)),
        isNot(contains('on_time_50')));
    expect(earnedTotalAchievements(prayers(50, PrayerStatus.onTime)),
        contains('on_time_50'));
  });

  group('T2: the streak across the edges of the lists', () {
    for (final openToday in [false, true]) {
      for (final days in [0, 1, 29, 30, 31, 32, 100, 120, 121, 200, 365, 366]) {
        test('$days days, today ${openToday ? 'still open' : 'complete'}',
            () async {
          final records = _completeDays(days, endsDaysAgo: openToday ? 1 : 0);
          final asked = <DateTime>[];
          final streak = await loadCurrentPrayerStreak((from) async {
            asked.add(from);
            return records.where((r) => !r.date.isBefore(from)).toList();
          }, _now);

          // The old query covered 366 days including today.
          expect(streak, openToday ? min(days, 365) : days);
          if (days < 29) expect(asked, hasLength(1));
        });
      }
    }
  });

  test('T11 (F79): Zuhr and old Dhuhr records both count', () {
    final week = _completeDays(7);
    expect(_recent(week), containsAll(['perfect_week', 'all_on_time_day']));

    final old = [
      for (final r in week)
        r.prayerName == 'Zuhr' ? r.copyWith(prayerName: 'Dhuhr') : r,
    ];
    expect(_recent(old), containsAll(['perfect_week', 'all_on_time_day']));

    final sixDays = _completeDays(6);
    expect(_recent(sixDays), isNot(contains('perfect_week')));
    final noZuhr = week.where((r) => r.prayerName != 'Zuhr').toList();
    expect(_recent(noZuhr), isNot(contains('all_on_time_day')));
    expect(_recent(noZuhr), isNot(contains('perfect_week')));
  });
}
