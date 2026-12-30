import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/dhikr.dart';
import 'achievement_service.dart';
import '../utils/firestore_read_log.dart';

/// Service for tracking dhikr (tasbeeh) sessions
class DhikrService {
  DhikrService._();

  static final DhikrService _instance = DhikrService._();
  static DhikrService get instance => _instance;

  // Lazy: forgetting an account must not require Firebase.
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  /// When the account's sessions of the last 30 days were made, newest 200, for
  /// the achievement check. Read once per app run, then kept up to date (F47g).
  String? _recentUid;
  List<DateTime> _recentSessions = [];

  /// Sessions of the last 30 days, at most 200 (the highest achievement).
  Future<int> recentSessionCount(String userId) async {
    final from = DateTime.now().subtract(const Duration(days: 30));
    if (_recentUid != userId) {
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('dhikr_sessions')
          .where('createdAt', isGreaterThanOrEqualTo: from.toIso8601String())
          .orderBy('createdAt', descending: true)
          .limit(200)
          .get();
      FirestoreReadLog.note('dhikr.recentSessionCount', snapshot.docs.length);
      final sessions = [
        for (final doc in snapshot.docs) DhikrSession.fromFirestore(doc).createdAt,
      ];
      if (snapshot.metadata.isFromCache) return sessions.length;
      _recentUid = userId;
      _recentSessions = sessions;
    }
    return _recentSessions.where((t) => !t.isBefore(from)).length;
  }

  /// Drops everything held for the account (sign-out, account deletion).
  void forgetAccount() {
    _recentUid = null;
    _recentSessions = [];
  }

  /// Record a completed dhikr session
  Future<bool> recordSession({
    required String userId,
    required String dhikrText,
    required int count,
    required int target,
  }) async {
    if (userId == 'guest_user') return true;
    try {
      final now = DateTime.now();
      final docRef = _firestore
          .collection('users')
          .doc(userId)
          .collection('dhikr_sessions')
          .doc();

      final session = DhikrSession(
        id: docRef.id,
        userId: userId,
        dhikrText: dhikrText,
        count: count,
        target: target,
        createdAt: now,
        completedAt: now,
      );

      await docRef.set(session.toFirestore());
      debugPrint('📿 Dhikr session recorded: $dhikrText x$count');
      if (_recentUid == userId) _recentSessions.add(now);
      // Check achievements in background (don't block)
      AchievementService.instance
          .checkAndAward(userId: userId, event: AchievementEvent.dhikr);
      return true;
    } catch (e) {
      debugPrint('❌ Error recording dhikr session: $e');
      return false;
    }
  }

  /// Get dhikr sessions for a date range
  Future<List<DhikrSession>> getSessionsForDateRange({
    required String userId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    if (userId == 'guest_user') return [];
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('dhikr_sessions')
          .where('createdAt', isGreaterThanOrEqualTo: startDate.toIso8601String())
          .where('createdAt', isLessThanOrEqualTo: endDate.toIso8601String())
          .orderBy('createdAt', descending: true)
          .get();
      FirestoreReadLog.note('dhikr.getSessionsForDateRange', snapshot.docs.length);

      return snapshot.docs.map((doc) => DhikrSession.fromFirestore(doc)).toList();
    } catch (e) {
      debugPrint('❌ Error getting dhikr sessions: $e');
      return [];
    }
  }

  /// Get dhikr statistics
  Future<DhikrStatistics> getStatistics({required String userId}) async {
    if (userId == 'guest_user') return DhikrStatistics.empty();
    try {
      final now = DateTime.now();
      final thirtyDaysAgo = now.subtract(const Duration(days: 30));

      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('dhikr_sessions')
          .where('createdAt', isGreaterThanOrEqualTo: thirtyDaysAgo.toIso8601String())
          .get();
      FirestoreReadLog.note('dhikr.getStatistics', snapshot.docs.length);

      final sessions = snapshot.docs.map((doc) => DhikrSession.fromFirestore(doc)).toList();

      int totalDhikrCount = 0;
      int todayCount = 0;
      final today = DateTime(now.year, now.month, now.day);

      for (final session in sessions) {
        totalDhikrCount += session.count;
        final sessionDate = DateTime(
          session.createdAt.year,
          session.createdAt.month,
          session.createdAt.day,
        );
        if (sessionDate == today) {
          todayCount += session.count;
        }
      }

      // Calculate streak
      int streakDays = 0;
      final allSnapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('dhikr_sessions')
          .orderBy('createdAt', descending: true)
          .limit(365)
          .get();
      FirestoreReadLog.note('dhikr.getStatistics(all)', allSnapshot.docs.length);

      final allSessions = allSnapshot.docs.map((doc) => DhikrSession.fromFirestore(doc)).toList();

      if (allSessions.isNotEmpty) {
        final Set<String> daysWithDhikr = {};
        for (final s in allSessions) {
          daysWithDhikr.add('${s.createdAt.year}-${s.createdAt.month}-${s.createdAt.day}');
        }

        DateTime checkDay = today;
        // Check if today has a session, if not start from yesterday
        if (!daysWithDhikr.contains('${checkDay.year}-${checkDay.month}-${checkDay.day}')) {
          checkDay = checkDay.subtract(const Duration(days: 1));
        }

        while (daysWithDhikr.contains('${checkDay.year}-${checkDay.month}-${checkDay.day}')) {
          streakDays++;
          checkDay = checkDay.subtract(const Duration(days: 1));
        }
      }

      return DhikrStatistics(
        totalSessions: sessions.length,
        totalDhikrCount: totalDhikrCount,
        todayCount: todayCount,
        streakDays: streakDays,
      );
    } catch (e) {
      debugPrint('❌ Error getting dhikr statistics: $e');
      return DhikrStatistics.empty();
    }
  }

  /// Get recent sessions (last 10)
  Future<List<DhikrSession>> getRecentSessions({required String userId, int limit = 10}) async {
    if (userId == 'guest_user') return [];
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('dhikr_sessions')
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get();
      FirestoreReadLog.note('dhikr.getRecentSessions', snapshot.docs.length);

      return snapshot.docs.map((doc) => DhikrSession.fromFirestore(doc)).toList();
    } catch (e) {
      debugPrint('❌ Error getting recent dhikr sessions: $e');
      return [];
    }
  }
}
