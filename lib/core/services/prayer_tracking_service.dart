import 'dart:convert';
import 'dart:io' show Platform;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/prayer_record.dart';
import '../models/prayer_time.dart';
import 'achievement_service.dart';
import 'notification_service.dart';
import 'prayer_alarm_service.dart';
import '../utils/firestore_read_log.dart';

/// Service for tracking prayer completion
/// Optimized with local caching and batched writes
class PrayerTrackingService {
  PrayerTrackingService._();

  static final PrayerTrackingService _instance = PrayerTrackingService._();
  static PrayerTrackingService get instance => _instance;

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Local cache for performance
  final Map<String, List<PrayerRecord>> _dailyCache = {};

  // Prayer names

  bool _isInitialized = false;

  // Guest local storage
  static const String _localPrayerRecordsKey = 'guest_prayer_records';
  final List<PrayerRecord> _localPrayerRecords = [];
  bool _localPrayerRecordsLoaded = false;

  bool _isGuest(String userId) => userId == 'guest_user';

  Future<List<PrayerRecord>> _getLocalRecords() async {
    if (!_localPrayerRecordsLoaded) {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_localPrayerRecordsKey);
      if (jsonStr != null) {
        final list = jsonDecode(jsonStr) as List;
        _localPrayerRecords.clear();
        _localPrayerRecords.addAll(
          list.map((e) => PrayerRecord.fromJson(e as Map<String, dynamic>)),
        );
      }
      _localPrayerRecordsLoaded = true;
    }
    return List.unmodifiable(_localPrayerRecords);
  }

  Future<void> _saveLocalRecords() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _localPrayerRecordsKey,
      jsonEncode(_localPrayerRecords.map((r) => r.toJson()).toList()),
    );
  }

  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;
    debugPrint('PrayerTrackingService: Initialized');
  }

  /// Record a completed prayer
  Future<bool> recordPrayer({
    required String userId,
    required String prayerName,
    required DateTime date,
    required DateTime prayedAt,
    PrayerStatus status = PrayerStatus.onTime,
    PrayerMethod method = PrayerMethod.congregation,
    String? notes,
  }) async {
    final normalizedDate = DateTime(date.year, date.month, date.day);

    if (_isGuest(userId)) {
      try {
        await _getLocalRecords();
        _localPrayerRecords.removeWhere(
          (r) => r.prayerName == prayerName && r.date == normalizedDate,
        );
        final record = PrayerRecord(
          id: '${prayerName}_${normalizedDate.millisecondsSinceEpoch}',
          userId: userId,
          prayerName: prayerName,
          date: normalizedDate,
          prayedAt: prayedAt,
          status: status,
          method: method,
          notes: notes,
        );
        _localPrayerRecords.add(record);
        await _saveLocalRecords();
        _updateCache(record);
        NotificationService.instance.cancelPostPrayerCheck(prayerName);
        debugPrint('PrayerTrackingService: Recorded local $prayerName for $date');
        return true;
      } catch (e) {
        debugPrint('PrayerTrackingService: Error recording local prayer - $e');
        return false;
      }
    }

    try {
      // Deterministic ID → re-marking the same prayer/day overwrites one doc
      // instead of creating a new auto-ID document each time.
      final docRef = _firestore
          .collection('users')
          .doc(userId)
          .collection('prayer_records')
          .doc(_recordDocId(prayerName, normalizedDate));

      final record = PrayerRecord(
        id: docRef.id,
        userId: userId,
        prayerName: prayerName,
        date: normalizedDate,
        prayedAt: prayedAt,
        status: status,
        method: method,
        notes: notes,
      );

      await docRef.set(record.toFirestore());

      // Update cache
      _updateCache(record);

      // Check achievements in background (don't block)
      AchievementService.instance.checkAndAward(userId: userId);

      // Cancel the post-prayer check notification (flutter_local_notifications not initialized on desktop)
      if (kIsWeb || (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux)) {
        NotificationService.instance.cancelPostPrayerCheck(prayerName);
      }

      // Mark prayer as tracked in native SharedPreferences so the 30-min check sees it
      try {
        const notificationIds = {
          'Fajr': 1001, 'Sunrise': 1002, 'Zuhr': 1003,
          'Asr': 1004, 'Maghrib': 1005, 'Isha': 1006,
        };
        await PrayerAlarmService.instance.markPrayerTracked(
          prayerName: prayerName,
          status: status.value,
        );
        await PrayerAlarmService.instance.cancelPostPrayerCheck(
          prayerName: prayerName,
          requestCode: notificationIds[prayerName] ?? 1000,
        );
      } catch (e) {
        debugPrint('PrayerTrackingService: Error marking native prayer tracked - $e');
      }

      debugPrint('PrayerTrackingService: Recorded $prayerName for $date');
      return true;
    } catch (e) {
      debugPrint('PrayerTrackingService: Error recording prayer - $e');
      return false;
    }
  }

  /// Get prayer records for a specific date.
  /// [forceRefresh] bypasses the in-memory cache and queries Firestore directly —
  /// required for cross-device sync (e.g. desktop picking up a prayer marked on phone).
  Future<List<PrayerRecord>> getPrayersForDate({
    required String userId,
    required DateTime date,
    bool forceRefresh = false,
  }) async {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final dayKey = _getDayKey(userId, date);

    if (_isGuest(userId)) {
      if (!forceRefresh && _dailyCache.containsKey(dayKey)) return _dailyCache[dayKey]!;
      final all = await _getLocalRecords();
      final records = all.where((r) => r.date == normalizedDate).toList();
      if (records.isNotEmpty) _dailyCache[dayKey] = records;
      return records;
    }

    // Check cache first (unless a fresh read is forced)
    if (!forceRefresh && _dailyCache.containsKey(dayKey)) {
      return _dailyCache[dayKey]!;
    }

    try {
      final startOfDay = normalizedDate;
      final endOfDay = startOfDay.add(const Duration(days: 1));

      // forceRefresh → server-first so changes made on another device are picked up
      final source = forceRefresh ? Source.server : Source.serverAndCache;
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('prayer_records')
          .where('date', isGreaterThanOrEqualTo: startOfDay.toIso8601String())
          .where('date', isLessThan: endOfDay.toIso8601String())
          .get(GetOptions(source: source));
      FirestoreReadLog.note('prayer_tracking.getPrayersForDate', snapshot.docs.length);

      final records = snapshot.docs.map((doc) => PrayerRecord.fromFirestore(doc)).toList();

      if (records.isNotEmpty) {
        _dailyCache[dayKey] = records;
      } else if (forceRefresh) {
        // Empty on a forced read = another device unmarked everything; clear stale cache
        _dailyCache.remove(dayKey);
      }

      return records;
    } catch (e) {
      debugPrint('PrayerTrackingService: Error getting prayers for date - $e');
      // Fall back to cache if the forced server read failed (e.g. offline)
      return _dailyCache[dayKey] ?? [];
    }
  }

  /// Real-time stream of a single day's prayer statuses (prayerName → status).
  /// Used on Android to replace 30-second Firestore polling — Firestore only
  /// charges for changed documents after the initial read, and cross-device
  /// changes arrive instantly. Not used on desktop (snapshots() is unreliable
  /// on Windows — see TaskService).
  Stream<Map<String, PrayerStatus>> watchDay({
    required String userId,
    required DateTime date,
  }) {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final startOfDay = normalizedDate;
    final endOfDay = startOfDay.add(const Duration(days: 1));
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('prayer_records')
        .where('date', isGreaterThanOrEqualTo: startOfDay.toIso8601String())
        .where('date', isLessThan: endOfDay.toIso8601String())
        .snapshots()
        .map((snap) {
      final map = <String, PrayerStatus>{};
      for (final doc in snap.docs) {
        final r = PrayerRecord.fromFirestore(doc);
        map[r.prayerName] = r.status;
      }
      // Keep the in-memory cache aligned so a subsequent getPrayersForDate hits fresh data.
      _dailyCache[_getDayKey(userId, normalizedDate)] =
          snap.docs.map((d) => PrayerRecord.fromFirestore(d)).toList();
      return map;
    });
  }

  /// Get prayer records for a date range
  Future<List<PrayerRecord>> getPrayersForDateRange({
    required String userId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    try {
      final startOfDay = DateTime(startDate.year, startDate.month, startDate.day);
      final endOfDay = DateTime(endDate.year, endDate.month, endDate.day)
          .add(const Duration(days: 1));

      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('prayer_records')
          .where('date', isGreaterThanOrEqualTo: startOfDay.toIso8601String())
          .where('date', isLessThan: endOfDay.toIso8601String())
          .get(const GetOptions(source: Source.serverAndCache));
      FirestoreReadLog.note('prayer_tracking.getPrayersForDateRange', snapshot.docs.length);

      return snapshot.docs.map((doc) => PrayerRecord.fromFirestore(doc)).toList();
    } catch (e) {
      debugPrint('PrayerTrackingService: Error getting prayers for range - $e');
      return [];
    }
  }

  /// Get daily summary for a date
  Future<DailyPrayerSummary> getDailySummary({
    required String userId,
    required DateTime date,
    bool forceRefresh = false,
  }) async {
    final records = await getPrayersForDate(userId: userId, date: date, forceRefresh: forceRefresh);

    final Map<String, PrayerStatus> prayerStatuses = {};

    // Only add prayers that have actual records
    for (final record in records) {
      prayerStatuses[record.prayerName] = record.status;
    }

    return DailyPrayerSummary(
      date: DateTime(date.year, date.month, date.day),
      prayers: prayerStatuses,
    );
  }

  /// Get prayer statistics for a date range
  Future<PrayerStatistics> getStatistics({
    required String userId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    try {
      final startOfDay = DateTime(startDate.year, startDate.month, startDate.day);
      final endOfDay = DateTime(endDate.year, endDate.month, endDate.day).add(const Duration(days: 1));

      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('prayer_records')
          .where('date', isGreaterThanOrEqualTo: startOfDay.toIso8601String())
          .where('date', isLessThan: endOfDay.toIso8601String())
          .orderBy('date', descending: false)
          .get();
      FirestoreReadLog.note('prayer_tracking.getStatistics', snapshot.docs.length);

      final records = snapshot.docs.map((doc) => PrayerRecord.fromFirestore(doc)).toList();

      // Deduplicate: keep last recorded status per prayer per day (same as getMonthData).
      // recordPrayer() uses .doc() (auto-ID), so re-recordings create new docs instead of
      // updating existing ones — without dedup the count inflates beyond 5×days.
      final Map<String, Map<String, PrayerStatus>> deduped = {};
      for (final record in records) {
        final dateKey = record.date.toIso8601String();
        deduped.putIfAbsent(dateKey, () => <String, PrayerStatus>{})[record.prayerName] = record.status;
      }

      int completedOnTime = 0;
      int completedLate = 0;
      int missed = 0;

      for (final dayStatuses in deduped.values) {
        for (final status in dayStatuses.values) {
          switch (status) {
            case PrayerStatus.onTime:
              completedOnTime++;
              break;
            case PrayerStatus.late:
              completedLate++;
              break;
            case PrayerStatus.missed:
              missed++;
              break;
            case PrayerStatus.excused:
              missed++;
              break;
          }
        }
      }

      final totalPrayers = completedOnTime + completedLate + missed;
      final completionRate = totalPrayers > 0
          ? (completedOnTime + completedLate) / totalPrayers
          : 0.0;

      // Calculate streaks
      final currentStreak = await calculateCurrentStreak(userId: userId);
      final bestStreak = await _calculateBestStreak(userId: userId);

      return PrayerStatistics(
        totalPrayers: totalPrayers,
        completedOnTime: completedOnTime,
        completedLate: completedLate,
        missed: missed,
        currentStreak: currentStreak,
        bestStreak: bestStreak,
        completionRate: completionRate,
      );
    } catch (e) {
      debugPrint('PrayerTrackingService: Error getting statistics - $e');
      return PrayerStatistics.empty();
    }
  }

  /// Get calendar data for a month
  Future<Map<DateTime, DailyPrayerSummary>> getMonthData({
    required String userId,
    required DateTime month,
  }) async {
    final Map<DateTime, DailyPrayerSummary> monthlyData = {};
    final startOfMonth = DateTime(month.year, month.month, 1);
    final endOfMonth = DateTime(month.year, month.month + 1, 1);

    if (_isGuest(userId)) {
      final all = await _getLocalRecords();
      final monthRecords = all.where(
        (r) => !r.date.isBefore(startOfMonth) && r.date.isBefore(endOfMonth),
      ).toList();

      final Map<String, List<PrayerRecord>> recordsByDate = {};
      for (final record in monthRecords) {
        recordsByDate.putIfAbsent(record.date.toIso8601String(), () => []).add(record);
      }
      for (final entry in recordsByDate.entries) {
        final date = DateTime.parse(entry.key);
        final Map<String, PrayerStatus> statuses = {};
        for (final record in entry.value) {
          statuses[record.prayerName] = record.status;
        }
        monthlyData[DateTime(date.year, date.month, date.day)] =
            DailyPrayerSummary(date: date, prayers: statuses);
      }
      return monthlyData;
    }

    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('prayer_records')
          .where('date', isGreaterThanOrEqualTo: startOfMonth.toIso8601String())
          .where('date', isLessThan: endOfMonth.toIso8601String())
          .get(const GetOptions(source: Source.serverAndCache));
      FirestoreReadLog.note('prayer_tracking.getMonthData', snapshot.docs.length);

      // Group by date
      final Map<String, List<PrayerRecord>> recordsByDate = {};
      for (final doc in snapshot.docs) {
        final record = PrayerRecord.fromFirestore(doc);
        final dateKey = record.date.toIso8601String();
        recordsByDate.putIfAbsent(dateKey, () => []).add(record);
      }

      // Create summaries for each day
      for (final entry in recordsByDate.entries) {
        final date = DateTime.parse(entry.key);
        final records = entry.value;

        final Map<String, PrayerStatus> prayerStatuses = {};
        for (final record in records) {
          prayerStatuses[record.prayerName] = record.status;
        }

        monthlyData[DateTime(date.year, date.month, date.day)] = DailyPrayerSummary(
          date: date,
          prayers: prayerStatuses,
        );
      }

      return monthlyData;
    } catch (e) {
      debugPrint('PrayerTrackingService: Error getting month data - $e');
      return {};
    }
  }

  /// Calculate current streak of completed prayers
  /// Optimized: single Firestore query instead of one per day
  Future<int> calculateCurrentStreak({required String userId}) async {
    if (_isGuest(userId)) {
      final all = await _getLocalRecords();
      return _streakFromRecords(all);
    }

    try {
      final now = DateTime.now();
      final startDate = now.subtract(const Duration(days: 365));
      final startOfDay = DateTime(startDate.year, startDate.month, startDate.day);

      // Single query to get all records from the past year
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('prayer_records')
          .where('date', isGreaterThanOrEqualTo: startOfDay.toIso8601String())
          .get(const GetOptions(source: Source.serverAndCache));
      FirestoreReadLog.note('prayer_tracking.calculateCurrentStreak', snapshot.docs.length);

      final records = snapshot.docs.map(PrayerRecord.fromFirestore).toList();
      return _streakFromRecords(records);
    } catch (e) {
      debugPrint('PrayerTrackingService: Error calculating current streak - $e');
      return 0;
    }
  }

  int _streakFromRecords(List<PrayerRecord> records) {
    final now = DateTime.now();
    final Map<String, Set<String>> prayersByDay = {};
    for (final record in records) {
      if (record.status != PrayerStatus.onTime && record.status != PrayerStatus.late) continue;
      final dayKey = '${record.date.year}-${record.date.month}-${record.date.day}';
      prayersByDay.putIfAbsent(dayKey, () => {}).add(record.prayerName);
    }

    int streak = 0;
    DateTime checkDate = DateTime(now.year, now.month, now.day);

    while (true) {
      final dayKey = '${checkDate.year}-${checkDate.month}-${checkDate.day}';
      final prayers = prayersByDay[dayKey];
      final isComplete = prayers != null && prayers.length >= 5;

      if (isComplete) {
        streak++;
        checkDate = checkDate.subtract(const Duration(days: 1));
      } else {
        final today = DateTime(now.year, now.month, now.day);
        if (checkDate == today) {
          checkDate = checkDate.subtract(const Duration(days: 1));
          continue;
        }
        break;
      }

      if (streak > 365) break;
    }
    return streak;
  }

  /// Calculate best streak ever (counts consecutive complete days, not individual records)
  Future<int> _calculateBestStreak({required String userId}) async {
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('prayer_records')
          .orderBy('date', descending: false)
          .limit(5000)
          .get();
      FirestoreReadLog.note('prayer_tracking._calculateBestStreak', snapshot.docs.length);

      if (snapshot.docs.isEmpty) return 0;

      // Group records by day, collect unique prayer names per day
      final Map<String, Set<String>> prayersByDay = {};
      for (final doc in snapshot.docs) {
        final record = PrayerRecord.fromFirestore(doc);
        if (record.status != PrayerStatus.onTime && record.status != PrayerStatus.late) continue;
        final dayKey = '${record.date.year}-${record.date.month}-${record.date.day}';
        prayersByDay.putIfAbsent(dayKey, () => {}).add(record.prayerName);
      }

      // Build sorted list of dates that are complete (all 5 prayers)
      final completeDays = <DateTime>[];
      for (final entry in prayersByDay.entries) {
        if (entry.value.length >= 5) {
          final parts = entry.key.split('-');
          completeDays.add(DateTime(
            int.parse(parts[0]),
            int.parse(parts[1]),
            int.parse(parts[2]),
          ));
        }
      }
      completeDays.sort();

      if (completeDays.isEmpty) return 0;

      // Find longest consecutive run
      int bestStreak = 1;
      int currentStreak = 1;
      for (int i = 1; i < completeDays.length; i++) {
        final diff = completeDays[i].difference(completeDays[i - 1]).inDays;
        if (diff == 1) {
          currentStreak++;
          if (currentStreak > bestStreak) bestStreak = currentStreak;
        } else if (diff > 1) {
          currentStreak = 1;
        }
      }

      return bestStreak;
    } catch (e) {
      debugPrint('PrayerTrackingService: Error calculating best streak - $e');
      return 0;
    }
  }

  /// Update local cache (one entry per prayer/day — mirrors the deterministic
  /// Firestore doc, so re-marking replaces instead of appending a duplicate).
  void _updateCache(PrayerRecord record) {
    final dayKey = _getDayKey(record.userId, record.date);
    final list = _dailyCache.putIfAbsent(dayKey, () => []);
    list.removeWhere((r) => r.prayerName == record.prayerName);
    list.add(record);
  }

  /// Remove a specific prayer record from cache (instead of clearing entire day)
  void _removeFromCache(String userId, DateTime date, String prayerName) {
    final dayKey = _getDayKey(userId, date);
    final cached = _dailyCache[dayKey];
    if (cached != null) {
      cached.removeWhere((r) => r.prayerName == prayerName);
      if (cached.isEmpty) {
        _dailyCache.remove(dayKey);
      }
    }
  }

  /// Get cache key for a day
  String _getDayKey(String userId, DateTime date) {
    return '${userId}_${date.year}_${date.month}_${date.day}';
  }

  /// Deterministic Firestore document ID for a prayer on a given day, e.g.
  /// "Fajr_2026-06-07". One doc per prayer per day → marking is idempotent
  /// (re-recording overwrites the same doc instead of creating duplicates).
  String _recordDocId(String prayerName, DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${prayerName}_${d.year}-$m-$day';
  }

  /// Clear cache
  void clearCache() {
    _dailyCache.clear();
    // Force reload from disk on next guest read
    _localPrayerRecordsLoaded = false;
    _localPrayerRecords.clear();
  }

  /// Delete a prayer record (for undo functionality)
  Future<bool> deletePrayerRecord({
    required String userId,
    required String prayerName,
    required DateTime date,
  }) async {
    final normalizedDate = DateTime(date.year, date.month, date.day);

    if (_isGuest(userId)) {
      try {
        await _getLocalRecords();
        final before = _localPrayerRecords.length;
        _localPrayerRecords.removeWhere(
          (r) => r.prayerName == prayerName && r.date == normalizedDate,
        );
        if (_localPrayerRecords.length < before) {
          await _saveLocalRecords();
          _removeFromCache(userId, date, prayerName);
          return true;
        }
        return false;
      } catch (e) {
        debugPrint('PrayerTrackingService: Error deleting local prayer - $e');
        return false;
      }
    }

    try {
      final normalizedDate = DateTime(date.year, date.month, date.day);
      final dateStr = normalizedDate.toIso8601String();

      debugPrint('🗑️ [DELETE] Looking for $prayerName with date=$dateStr for user $userId');

      // Simple query: just filter by prayerName (equality only, no composite index needed)
      // Then filter by date client-side
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('prayer_records')
          .where('prayerName', isEqualTo: prayerName)
          .get();
      FirestoreReadLog.note('prayer_tracking.deletePrayerRecord', snapshot.docs.length);

      debugPrint('🗑️ [DELETE] Found ${snapshot.docs.length} records for $prayerName');

      // Delete ALL matching docs for this prayer/day — catches both the new
      // deterministic-ID doc and any legacy auto-ID duplicates, so unmark
      // fully clears the prayer instead of leaving an old copy behind.
      bool deletedAny = false;
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final storedDate = data['date'] as String?;
        if (storedDate == dateStr) {
          await doc.reference.delete();
          deletedAny = true;
          debugPrint('🗑️ [DELETE] Deleted ${doc.id} ($prayerName for $dateStr)');
        }
      }

      if (deletedAny) {
        _removeFromCache(userId, date, prayerName);
        return true;
      }

      debugPrint('🗑️ [DELETE] No matching record found for $prayerName on $dateStr');
      return false;
    } catch (e) {
      debugPrint('PrayerTrackingService: Error deleting prayer record - $e');

      // Fallback: fetch all records and filter completely client-side
      try {
        debugPrint('🗑️ [DELETE] Trying fallback: fetch all and filter...');
        final dateStr = DateTime(date.year, date.month, date.day).toIso8601String();

        final allSnapshot = await _firestore
            .collection('users')
            .doc(userId)
            .collection('prayer_records')
            .get();
        FirestoreReadLog.note('prayer_tracking.deletePrayerRecord(all)', allSnapshot.docs.length);

        bool deletedAny = false;
        for (final doc in allSnapshot.docs) {
          final data = doc.data();
          if (data['prayerName'] == prayerName && data['date'] == dateStr) {
            await doc.reference.delete();
            deletedAny = true;
            debugPrint('🗑️ [DELETE] Deleted ${doc.id} via fallback');
          }
        }
        if (deletedAny) {
          _removeFromCache(userId, date, prayerName);
          return true;
        }
      } catch (e2) {
        debugPrint('PrayerTrackingService: Fallback also failed - $e2');
      }

      return false;
    }
  }

  /// Delete prayer records for today where the record was created before
  /// the prayer's Adhan — i.e. impossible to have been created by any
  /// legitimate user action.  Notification paths fire at adhan time and may
  /// write [prayedAt] equal to [prayer.time]; those are valid and must not
  /// be removed.  The 20-minute in-app guard ([canMarkPrayer]) is enforced
  /// by the UI, not by this cleanup.
  /// Called once per day from the prayer times side-effects block to clean up
  /// any records produced by historical bugs.
  Future<void> cleanupFuturePrayerRecords({
    required String userId,
    required List<PrayerTime> prayerTimes,
  }) async {
    if (_isGuest(userId)) return;
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final records = await getPrayersForDate(userId: userId, date: today);
      for (final record in records) {
        final prayer = prayerTimes.where((p) => p.name == record.prayerName).firstOrNull;
        if (prayer == null) continue;
        // prayedAt before adhan = truly impossible (prayer hadn't started yet)
        if (record.prayedAt.isBefore(prayer.time)) {
          await deletePrayerRecord(
            userId: userId,
            prayerName: record.prayerName,
            date: today,
          );
          debugPrint('🧹 Removed invalid prayer record: ${record.prayerName} (prayedAt=${record.prayedAt}, adhan=${prayer.time})');
        }
      }
    } catch (e) {
      debugPrint('PrayerTrackingService: cleanupFuturePrayerRecords error - $e');
    }
  }

  /// Dispose
  void dispose() {
    clearCache();
    _isInitialized = false;
  }
}
