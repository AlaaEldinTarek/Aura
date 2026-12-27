import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'dart:io' show Platform;
import '../models/prayer_time.dart';
import '../models/prayer_record.dart';
import 'background_service_manager.dart';
import 'notification_service.dart';
import 'prayer_tracking_service.dart';

/// Service for scheduling native Android alarms at exact prayer times
/// These alarms trigger adhan playback via PrayerAlarmReceiver
class PrayerAlarmService {
  PrayerAlarmService._();

  static final PrayerAlarmService _instance = PrayerAlarmService._();
  static PrayerAlarmService get instance => _instance;

  static const String _channelName = 'com.aura.hala/prayer_alarms';
  final MethodChannel _channel = const MethodChannel(_channelName);

  bool _isInitialized = false;

  static bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  /// Initialize the prayer alarm service
  Future<void> initialize() async {
    if (_isInitialized) return;
    if (!_isAndroid) { _isInitialized = true; return; }

    // Set up method call handler for native callbacks
    _channel.setMethodCallHandler(_handleMethodCall);

    _isInitialized = true;
    debugPrint('PrayerAlarmService: Initialized');
  }

  /// Handle method calls from native side
  Future<dynamic> _handleMethodCall(MethodCall call) async {
    debugPrint('PrayerAlarmService: Received call from native: ${call.method}');

    // Handle prayer alarm triggered from native Android
    if (call.method == 'onPrayerAlarmTriggered') {
      final arguments = call.arguments as Map<dynamic, dynamic>?;
      if (arguments != null) {
        final prayerName = arguments['prayerName'] as String?;
        final prayerNameAr = arguments['prayerNameAr'] as String?;
        final language = arguments['language'] as String? ?? 'en';

        if (prayerName != null && prayerNameAr != null) {
          debugPrint('🔔 [PRAYER_ALARM] Alarm triggered for $prayerName');

          // Show notification at exact prayer time
          try {
            await NotificationService.instance.showPrayerTimeNotification(
              prayerName: prayerName,
              prayerNameAr: prayerNameAr,
              language: language,
            );
          } catch (e) {
            debugPrint('❌ [PRAYER_ALARM] Error showing notification: $e');
          }
        }
      }
    }

    return null;
  }

  /// Schedule a native alarm for a specific prayer time
  /// This will trigger adhan playback at the exact prayer time
  Future<void> schedulePrayerAlarm({
    required String prayerName,
    required String prayerNameAr,
    required DateTime prayerTime,
    required int requestCode,
  }) async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      final timeMillis = prayerTime.millisecondsSinceEpoch;

      await _channel.invokeMethod('schedulePrayerAlarm', {
        'prayerName': prayerName,
        'prayerNameAr': prayerNameAr,
        'prayerTime': timeMillis,
        'requestCode': requestCode,
      });

      debugPrint('PrayerAlarmService: Scheduled alarm for $prayerName at ${prayerTime.toLocal()}');
    } catch (e) {
      debugPrint('PrayerAlarmService: Error scheduling alarm for $prayerName - $e');
    }
  }

  /// Schedule a 10-minute reminder alarm before prayer time
  /// This will show a notification 10 minutes before the prayer
  Future<void> scheduleReminderAlarm({
    required String prayerName,
    required String prayerNameAr,
    required DateTime prayerTime,
    required int requestCode,
  }) async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('scheduleReminderAlarm', {
        'prayerName': prayerName,
        'prayerNameAr': prayerNameAr,
        'prayerTime': prayerTime.millisecondsSinceEpoch,
        'requestCode': requestCode,
      });

      debugPrint('PrayerAlarmService: Scheduled reminder alarm for $prayerName (10 min before ${prayerTime.toLocal()})');
    } catch (e) {
      debugPrint('PrayerAlarmService: Error scheduling reminder alarm for $prayerName - $e');
    }
  }

  /// Schedule native alarms for all prayer times
  Future<void> scheduleDailyPrayerAlarms(List<PrayerTime> prayerTimes) async {
    if (!_isInitialized) {
      await initialize();
    }

    // Start foreground service to keep app alive for prayer alerts
    try {
      await BackgroundServiceManager.instance.startForegroundService();
      debugPrint('✅ [PRAYER ALARMS] Foreground service started for prayer alerts');
    } catch (e) {
      debugPrint('⚠️ [PRAYER ALARMS] Could not start foreground service: $e');
    }

    debugPrint('🔔 [PRAYER ALARMS] Scheduling alarms for ${prayerTimes.length} prayers');

    // Notification IDs for each prayer (must match native IDs)
    const notificationIds = {
      'Fajr': 1001,
      'Sunrise': 1002,
      'Zuhr': 1003,
      'Asr': 1004,
      'Maghrib': 1005,
      'Isha': 1006,
    };

    final now = DateTime.now();

    for (final prayer in prayerTimes) {
      // Skip Sunrise for notifications and reminders
      if (prayer.name == 'Sunrise') continue;

      final requestCode = notificationIds[prayer.name] ?? 1000;

      // Only schedule if prayer time is in the future
      if (prayer.time.isAfter(now)) {
        // Schedule the prayer time alarm (for adhan)
        await schedulePrayerAlarm(
          prayerName: prayer.name,
          prayerNameAr: prayer.nameAr,
          prayerTime: prayer.time,
          requestCode: requestCode,
        );

      } else {
        debugPrint('⏭️ [PRAYER ALARMS] Skipping ${prayer.name} - time has passed');
      }
    }
  }

  /// Test adhan playback immediately (for debugging)
  Future<void> testAdhanNow(String prayerName) async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      debugPrint('🧪 [PRAYER ALARMS] Testing adhan for $prayerName NOW');
      await _channel.invokeMethod('testAdhanNow', {'prayerName': prayerName});
    } catch (e) {
      debugPrint('❌ [PRAYER ALARMS] Error testing adhan - $e');
    }
  }

  /// Dev tile only (7 taps on Version): fires the real post-prayer azkar trigger now (card and screen) for [prayerName] (T6).
  Future<void> testAzkarNow(String prayerName, String prayerNameAr) async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('testAzkarNow', {
        'prayerName': prayerName,
        'prayerNameAr': prayerNameAr,
      });
    } catch (e) {
      debugPrint('❌ [PRAYER ALARMS] Error firing test azkar - $e');
    }
  }

  /// Dev tile only (7 taps on Version): posts the real Jumu'ah card now with a fake Zuhr 30 minutes ahead (T7).
  Future<void> testJumuahNow() async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('testJumuahNow');
    } catch (e) {
      debugPrint('❌ [PRAYER ALARMS] Error posting test Jumu-ah card - $e');
    }
  }

  /// Dev tile only (7 taps on Version): posts the real daily-summary row now with 3 untracked prayers.
  Future<void> testDailySummaryNow() async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('testDailySummaryNow');
    } catch (e) {
      debugPrint('❌ [PRAYER ALARMS] Error posting test daily summary - $e');
    }
  }

  /// Dev tile only (7 taps on Version): shows the real task digest card now with the given real counts (T4).
  Future<void> testDigestNow(int todayCount, int overdueCount) async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('testDigestNow', {
        'todayCount': todayCount,
        'overdueCount': overdueCount,
      });
    } catch (e) {
      debugPrint('❌ [PRAYER ALARMS] Error showing test digest - $e');
    }
  }

  /// Dev tile only (7 taps on Version): shows the real post-prayer check for [prayerName] now
  /// (docs/designs/fix-post-check-remind-later.md).
  Future<void> testPostCheckNow(
      String prayerName, String prayerNameAr, DateTime prayerTime) async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('testPostCheckNow', {
        'prayerName': prayerName,
        'prayerNameAr': prayerNameAr,
        'prayerTime': prayerTime.millisecondsSinceEpoch,
      });
    } catch (e) {
      debugPrint('❌ [PRAYER ALARMS] Error showing test post-check - $e');
    }
  }

  /// Check if exact alarm permission is granted
  Future<bool> canScheduleExactAlarms() async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      final result = await _channel.invokeMethod('canScheduleExactAlarms');
      return result == true;
    } catch (e) {
      debugPrint('❌ [PRAYER ALARMS] Error checking exact alarm permission - $e');
      return false;
    }
  }

  /// Open exact alarm settings for the user
  Future<void> openExactAlarmSettings() async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('openExactAlarmSettings');
    } catch (e) {
      debugPrint('❌ [PRAYER ALARMS] Error opening settings - $e');
    }
  }

  /// Cancel all prayer alarms
  Future<void> cancelAllAlarms() async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('cancelAllPrayerAlarms');
      debugPrint('PrayerAlarmService: All alarms cancelled');
    } catch (e) {
      debugPrint('PrayerAlarmService: Error cancelling alarms - $e');
    }
  }

  /// F70: cancel every Aura alarm (native AlarmManager), WorkManager job, foreground
  /// service and all Android notifications in one native call (AlarmCleanup.cancelAll).
  /// Called at logout after a successful sign-out (spec P3, D3).
  Future<void> cancelAllAppAlarms() async {
    if (!_isInitialized) {
      await initialize();
    }
    try {
      await _channel.invokeMethod('cancelAllAppAlarms');
      debugPrint('🧹 [PRAYER ALARMS] cancelAllAppAlarms done');
    } catch (e) {
      debugPrint('❌ [PRAYER ALARMS] cancelAllAppAlarms failed: $e');
    }
  }

  /// Re-arm only the pre-prayer reminder alarms (request codes 2101-2106) with
  /// the current lead time. Touches no adhan, post-check or azkar alarm.
  Future<void> rearmReminderAlarms() async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('rearmReminderAlarms');
      debugPrint('PrayerAlarmService: Reminder alarms re-armed');
    } catch (e) {
      debugPrint('PrayerAlarmService: Error re-arming reminder alarms - $e');
    }
  }

  /// Cancel only the pre-prayer reminder alarms (request codes 2101-2106).
  Future<void> cancelReminderAlarms() async {
    if (!_isInitialized) {
      await initialize();
    }

    try {
      await _channel.invokeMethod('cancelReminderAlarms');
      debugPrint('PrayerAlarmService: Reminder alarms cancelled');
    } catch (e) {
      debugPrint('PrayerAlarmService: Error cancelling reminder alarms - $e');
    }
  }

  /// Schedule a post-prayer check alarm 30 minutes after prayer time
  Future<void> schedulePostPrayerCheck({
    required String prayerName,
    required String prayerNameAr,
    required DateTime prayerTime,
    required int requestCode,
  }) async {
    if (!_isInitialized) await initialize();
    try {
      await _channel.invokeMethod('schedulePostPrayerCheck', {
        'prayerName': prayerName,
        'prayerNameAr': prayerNameAr,
        'prayerTime': prayerTime.millisecondsSinceEpoch,
        'requestCode': requestCode,
      });
      debugPrint('PrayerAlarmService: Scheduled post-prayer check for $prayerName');
    } catch (e) {
      debugPrint('PrayerAlarmService: Error scheduling post-prayer check - $e');
    }
  }

  /// Cancel a pending post-prayer check alarm
  Future<void> cancelPostPrayerCheck({
    required String prayerName,
    required int requestCode,
  }) async {
    if (!_isInitialized) await initialize();
    try {
      await _channel.invokeMethod('cancelPostPrayerCheck', {
        'prayerName': prayerName,
        'requestCode': requestCode,
      });
    } catch (e) {
      debugPrint('PrayerAlarmService: Error cancelling post-prayer check - $e');
    }
  }

  /// Mark prayer as tracked in native SharedPreferences so 30-min check sees it
  Future<void> markPrayerTracked({
    required String prayerName,
    required String status,
  }) async {
    if (!_isInitialized) await initialize();
    try {
      await _channel.invokeMethod('markPrayerTracked', {
        'prayerName': prayerName,
        'status': status,
      });
    } catch (e) {
      debugPrint('PrayerAlarmService: Error marking prayer tracked - $e');
    }
  }

  /// Get prayer statuses saved by native side (from notification action buttons)
  /// Returns map like {"prayer_status_Zuhr_2026-04-26": "on_time", ...}
  Future<Map<String, String>> getNativePrayerStatuses() async {
    if (!_isInitialized) await initialize();
    try {
      final result = await _channel.invokeMethod('getNativePrayerStatuses');
      if (result is Map) {
        return result.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (e) {
      debugPrint('PrayerAlarmService: Error getting native statuses - $e');
    }
    return {};
  }

  /// Clear a specific native prayer status after syncing
  Future<void> clearNativePrayerStatus(String key) async {
    if (!_isInitialized) await initialize();
    try {
      await _channel.invokeMethod('clearNativePrayerStatus', {'key': key});
    } catch (e) {
      debugPrint('PrayerAlarmService: Error clearing native status - $e');
    }
  }

  /// Sync native prayer statuses to Firestore.
  /// Returns true if at least one status was synced (caller should reload UI).
  Future<bool> syncNativePrayerStatuses(String userId) async {
    try {
      final statuses = await getNativePrayerStatuses();
      if (statuses.isEmpty) return false;

      debugPrint('🔄 [SYNC] Found ${statuses.length} native prayer statuses to sync');

      for (final entry in statuses.entries) {
        final key = entry.key; // e.g. "prayer_status_Zuhr_2026-04-26"
        final status = entry.value; // "on_time", "late", "missed"

        // Parse: prayer_status_{name}_{date}
        final parts = key.replaceFirst('prayer_status_', '').split('_');
        if (parts.length < 2) continue;

        final dateStr = parts.last; // "2026-04-26"
        final prayerName = parts.sublist(0, parts.length - 1).join('_'); // "Zuhr"

        // Map status to PrayerStatus
        final prayerStatus = status == 'on_time'
            ? PrayerStatus.onTime
            : status == 'late'
                ? PrayerStatus.late
                : PrayerStatus.missed;

        final date = DateTime.parse(dateStr);

        final synced = await PrayerTrackingService.instance.recordPrayer(
          userId: userId,
          prayerName: prayerName,
          date: date,
          prayedAt: DateTime.now(),
          status: prayerStatus,
          method: PrayerMethod.alone,
          notes: 'Logged via notification reminder',
        );

        if (synced) {
          await clearNativePrayerStatus(key);
        } else {
          debugPrint('⚠️ [SYNC] recordPrayer failed for $key — keeping for retry');
        }
      }

      debugPrint('✅ [SYNC] Native prayer statuses synced to Firestore');
      return true;
    } catch (e) {
      debugPrint('❌ [SYNC] Error syncing native prayer statuses - $e');
      return false;
    }
  }

  /// Schedule the daily prayer summary notification at [timeStr] (format "HH:mm")
  Future<void> scheduleDailySummary(String timeStr) async {
    try {
      await _channel.invokeMethod('scheduleDailySummary', {'time': timeStr});
      debugPrint('📅 [DAILY_SUMMARY] Scheduled for $timeStr');
    } catch (e) {
      debugPrint('❌ [DAILY_SUMMARY] Failed to schedule: $e');
    }
  }

  /// Cancel the daily prayer summary notification
  Future<void> cancelDailySummary() async {
    try {
      await _channel.invokeMethod('cancelDailySummary');
      debugPrint('📅 [DAILY_SUMMARY] Cancelled');
    } catch (e) {
      debugPrint('❌ [DAILY_SUMMARY] Failed to cancel: $e');
    }
  }

  /// Dispose of resources
  void dispose() {
    _isInitialized = false;
    debugPrint('PrayerAlarmService: Disposed');
  }
}
