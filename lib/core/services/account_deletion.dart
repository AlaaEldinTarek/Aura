import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'guest_task_store.dart';
import 'logout_cleanup.dart';
import 'prayer_alarm_service.dart';
import 'task_widget_service.dart';

/// Every subcollection of `users/{uid}`. Must match
/// `.project-docs/contracts/firestore-paths.md` (checked by a test).
const accountCollections = [
  'tasks',
  'prayer_records',
  'achievements',
  'dhikr_sessions',
  'wird',
];

/// The account's Firestore tree, replaced in tests.
abstract interface class AccountCloud {
  /// Up to one batch of document ids, read from the server. Throws offline.
  Future<List<String>> ids(String uid, String collection);

  /// Completes only after the server confirmed.
  Future<void> delete(String uid, String collection, List<String> ids);

  Future<void> deleteUserDocument(String uid);
}

class FirestoreAccountCloud implements AccountCloud {
  static const _batchSize = 400; // Firestore allows 500 writes per batch.
  static const _timeout = Duration(seconds: 30);

  DocumentReference<Map<String, dynamic>> _user(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid);

  @override
  Future<List<String>> ids(String uid, String collection) async {
    final found = await _user(uid)
        .collection(collection)
        .limit(_batchSize)
        .get(const GetOptions(source: Source.server))
        .timeout(_timeout);
    return [for (final doc in found.docs) doc.id];
  }

  @override
  Future<void> delete(String uid, String collection, List<String> ids) {
    final batch = FirebaseFirestore.instance.batch();
    for (final id in ids) {
      batch.delete(_user(uid).collection(collection).doc(id));
    }
    return batch.commit().timeout(_timeout);
  }

  @override
  Future<void> deleteUserDocument(String uid) =>
      _user(uid).delete().timeout(_timeout);
}

/// Deletes the signed-in account (docs/designs/feature-account-deletion.md).
/// The caller has already confirmed the user's identity.
///
/// The cloud data goes first: once the login is gone, the Firestore rules no
/// longer let anyone delete it. Throws if the cloud data or the login could not
/// be deleted; running it again is safe.
class AccountDeletion {
  AccountDeletion({
    AccountCloud? cloud,
    Future<void> Function()? deleteLogin,
    Future<void> Function(String uid)? cleanPhone,
  })  : _cloud = cloud ?? FirestoreAccountCloud(),
        _deleteLogin = deleteLogin ?? AuthService.instance.deleteAccount,
        _cleanPhone = cleanPhone ?? clearAccountFromPhone;

  static const _maxPasses = 5;

  final AccountCloud _cloud;
  final Future<void> Function() _deleteLogin;
  final Future<void> Function(String uid) _cleanPhone;

  Future<void> run(String uid) async {
    await _deleteCloudData(uid);
    await _deleteLogin();
    await _cleanPhone(uid);
  }

  /// Repeats until a whole pass finds nothing, so a document written while the
  /// deletion runs is removed too.
  Future<void> _deleteCloudData(String uid) async {
    for (var pass = 0; pass < _maxPasses; pass++) {
      var found = false;
      for (final collection in accountCollections) {
        var ids = await _cloud.ids(uid, collection);
        while (ids.isNotEmpty) {
          found = true;
          await _cloud.delete(uid, collection, ids);
          ids = await _cloud.ids(uid, collection);
        }
      }
      if (!found) {
        await _cloud.deleteUserDocument(uid);
        return;
      }
    }
    throw StateError('Account data keeps being written');
  }
}

/// Personal data in the Flutter prefs. Device settings (language, theme,
/// calculation method, location) and guest records are not listed, so they stay.
@visibleForTesting
bool isAccountPrefsKey(String key) =>
    const {
      'task_streak_count',
      'task_streak_date',
      'azkar_state',
      'azkar_streak_date',
      'custom_dhikr_presets',
      'quran_bookmarks',
      'quran_reading_progress',
      'offline_operation_queue',
      'guest_sync_prompt_uid',
      'pending_guest_migration_uid',
      'pending_complete_task_id',
    }.contains(key) ||
    key.startsWith('wird_') ||
    key.startsWith('task_snoozed_until_');

/// Removes the deleted account's data from this device. Never throws: the
/// account is already gone, so one failed step must not stop the others.
Future<void> clearAccountFromPhone(
  String uid, {
  Future<void> Function()? stopAlarms,
  Future<void> Function()? clearPrayerStatuses,
  Future<void> Function()? clearTaskWidgets,
}) async {
  final steps = <String, Future<void> Function()>{
    'stopAlarms': stopAlarms ?? logoutCleanup,
    'prefs': () async {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where(isAccountPrefsKey).toList()) {
        await prefs.remove(key);
      }
    },
    'acceptedGuestTasks': () => GuestTaskStore.instance.removeOwned(uid),
    'prayerStatuses': clearPrayerStatuses ?? _clearNativePrayerStatuses,
    // After the prefs, because the widget also shows the task streak.
    'taskWidgets': clearTaskWidgets ??
        () => TaskWidgetService.instance.saveTasks(tasks: []),
  };
  for (final MapEntry(key: name, value: step) in steps.entries) {
    try {
      await step();
    } catch (e) {
      debugPrint('❌ [DELETE_ACCOUNT] $name failed: $e');
    }
  }
}

Future<void> _clearNativePrayerStatuses() async {
  final alarms = PrayerAlarmService.instance;
  for (final key in (await alarms.getNativePrayerStatuses()).keys) {
    await alarms.clearNativePrayerStatus(key);
  }
}
