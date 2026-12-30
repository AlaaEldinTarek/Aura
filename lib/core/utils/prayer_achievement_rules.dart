import '../models/prayer_record.dart';

// Pure rules over a list of prayer records, tested without Firebase
// (docs/designs/fix-f47g.md).

/// Days in the list that most rules need: today and the 30 days before it.
const kRecentPrayerDays = 31;

/// Days in the list for the totals: today and the 365 days before it.
const kYearPrayerDays = 366;

/// First day of a list of [days] days that ends today.
DateTime firstDayOf(int days, DateTime now) =>
    DateTime(now.year, now.month, now.day - (days - 1));

/// Prayer achievements that depend on the 365-day totals.
const kPrayerTotalAchievements = {
  'first_prayer',
  'prayers_100',
  'prayers_500',
  'on_time_50',
};

const kPrayerStreakAchievements = {
  'streak_7',
  'streak_30',
  'streak_100',
  'streak_365',
};

/// Prayer achievements that the last 31 days decide.
const kRecentPrayerAchievements = {
  'perfect_day',
  'consistency_80',
  'perfect_week',
  'early_bird',
  'night_prayer',
  'fajr_streak_30',
  'isha_streak_30',
  'all_on_time_day',
};

/// Completed prayers needed in the 30-day window for `consistency_80`: 80% of
/// 30 days x 5 prayers. Without a minimum, one logged prayer is 1 of 1 = 100%
/// and a brand-new account earned "Regular Prayer" with "First Step".
const int kConsistency80MinCompleted = 120;

/// `consistency_80` (80% or more over 30 days): the rate must hold AND there
/// must be about 30 days of real tracking behind it.
bool consistency80Qualifies({
  required double completionRate,
  required int completedPrayers,
}) =>
    completionRate >= 0.8 && completedPrayers >= kConsistency80MinCompleted;

/// Counts one status per prayer and day. Old accounts may hold duplicates; the
/// last one in [records] counts.
PrayerStatistics prayerStatistics(Iterable<PrayerRecord> records) {
  final statuses = <(DateTime, String), PrayerStatus>{
    for (final r in records) (r.date, r.prayerName): r.status,
  };
  var onTime = 0, late = 0, missed = 0;
  for (final status in statuses.values) {
    switch (status) {
      case PrayerStatus.onTime:
        onTime++;
      case PrayerStatus.late:
        late++;
      case PrayerStatus.missed || PrayerStatus.excused:
        missed++;
    }
  }
  final total = onTime + late + missed;
  return PrayerStatistics(
    totalPrayers: total,
    completedOnTime: onTime,
    completedLate: late,
    missed: missed,
    completionRate: total > 0 ? (onTime + late) / total : 0,
  );
}

/// Days in a row with all five prayers completed. Today does not break the
/// streak while it is still open.
int currentPrayerStreak(Iterable<PrayerRecord> records, DateTime now) {
  final prayersByDay = <DateTime, Set<String>>{};
  for (final r in records) {
    if (r.status != PrayerStatus.onTime && r.status != PrayerStatus.late) {
      continue;
    }
    prayersByDay
        .putIfAbsent(DateTime(r.date.year, r.date.month, r.date.day), () => {})
        .add(r.prayerName);
  }
  bool complete(int daysAgo) =>
      (prayersByDay[DateTime(now.year, now.month, now.day - daysAgo)]?.length ??
          0) >=
      5;

  var streak = 0;
  for (var day = complete(0) ? 0 : 1; complete(day); day++) {
    streak++;
    if (streak > 365) break;
  }
  return streak;
}

/// [currentPrayerStreak] that asks [since] for older days only while the streak
/// is still unbroken at the start of the list.
Future<int> loadCurrentPrayerStreak(
  Future<List<PrayerRecord>> Function(DateTime from) since,
  DateTime now,
) async {
  var streak = 0;
  for (final days in const [kRecentPrayerDays, 121, kYearPrayerDays]) {
    streak = currentPrayerStreak(await since(firstDayOf(days, now)), now);
    if (streak < days - 1) break;
  }
  return streak;
}

Set<String> earnedStreakAchievements(int streak) => {
      if (streak >= 7) 'streak_7',
      if (streak >= 30) 'streak_30',
      if (streak >= 100) 'streak_100',
      if (streak >= 365) 'streak_365',
    };

/// [year]: the records of the last [kYearPrayerDays] days.
Set<String> earnedTotalAchievements(Iterable<PrayerRecord> year) {
  final stats = prayerStatistics(year);
  return {
    if (stats.completedTotal > 0) 'first_prayer',
    if (stats.completedTotal >= 100) 'prayers_100',
    if (stats.completedTotal >= 500) 'prayers_500',
    if (stats.completedOnTime >= 50) 'on_time_50',
  };
}

/// [recent]: the records of the last [kRecentPrayerDays] days.
Set<String> earnedRecentAchievements(
    Iterable<PrayerRecord> recent, DateTime now) {
  final byDay = <DateTime, List<PrayerRecord>>{};
  for (final r in recent) {
    byDay
        .putIfAbsent(DateTime(r.date.year, r.date.month, r.date.day), () => [])
        .add(r);
  }
  List<PrayerRecord> day(int daysAgo) =>
      byDay[DateTime(now.year, now.month, now.day - daysAgo)] ?? const [];

  /// Every one of the last [days] days has [prayer] with a status [ok] accepts.
  bool every(int days, String prayer, bool Function(PrayerStatus) ok) {
    for (var i = 0; i < days; i++) {
      if (!day(i)
          .any((r) => _canonical(r.prayerName) == prayer && ok(r.status))) {
        return false;
      }
    }
    return true;
  }

  bool onTime(PrayerStatus s) => s == PrayerStatus.onTime;
  bool notMissed(PrayerStatus s) => s != PrayerStatus.missed;

  final today = DailyPrayerSummary(
    date: DateTime(now.year, now.month, now.day),
    prayers: {for (final r in day(0)) r.prayerName: r.status},
  );
  final stats = prayerStatistics(recent);

  return {
    if (today.isComplete) 'perfect_day',
    if (consistency80Qualifies(
      completionRate: stats.completionRate,
      completedPrayers: stats.completedTotal,
    ))
      'consistency_80',
    if (kPrayerNames.every((p) => every(7, p, notMissed))) 'perfect_week',
    if (every(7, 'Fajr', onTime)) 'early_bird',
    if (every(7, 'Isha', onTime)) 'night_prayer',
    if (every(30, 'Fajr', onTime)) 'fajr_streak_30',
    if (every(30, 'Isha', onTime)) 'isha_streak_30',
    if (kPrayerNames.every((p) => every(1, p, onTime))) 'all_on_time_day',
  };
}

/// Records use 'Zuhr'; old ones may say 'Dhuhr' (F79).
String _canonical(String name) => name == 'Dhuhr' ? 'Zuhr' : name;
