import 'dart:convert';
import 'dart:io';

import 'package:aura_app/core/services/account_deletion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCloud implements AccountCloud {
  _FakeCloud(this.docs, this.log);

  final Map<String, Set<String>> docs;
  final List<String> log;
  bool offline = false;
  bool failDelete = false;
  bool userDocument = true;

  /// Runs once, after the last collection was emptied for the first time.
  void Function()? afterSweep;

  @override
  Future<List<String>> ids(String uid, String collection) async {
    if (offline) throw Exception('offline');
    return (docs[collection] ?? const {}).take(400).toList();
  }

  @override
  Future<void> delete(String uid, String collection, List<String> ids) async {
    if (failDelete) throw Exception('server error');
    expect(ids.length, lessThanOrEqualTo(500), reason: 'Firestore batch limit');
    docs[collection]!.removeAll(ids);
    log.add('cloud');
    if (collection == accountCollections.last) {
      final hook = afterSweep;
      afterSweep = null;
      hook?.call();
    }
  }

  @override
  Future<void> deleteUserDocument(String uid) async {
    userDocument = false;
    log.add('user document');
  }

  bool get isEmpty => !userDocument && docs.values.every((ids) => ids.isEmpty);
}

void main() {
  late List<String> log;
  late _FakeCloud cloud;

  setUp(() {
    log = [];
    cloud = _FakeCloud({
      for (final c in accountCollections) c: {'$c-1'},
    }, log);
  });

  AccountDeletion deletion({Future<void> Function()? deleteLogin}) =>
      AccountDeletion(
        cloud: cloud,
        deleteLogin: deleteLogin ?? () async => log.add('login'),
        cleanPhone: (uid) async => log.add('phone $uid'),
      );

  test('T1: cloud data, then the login, then the phone', () async {
    await deletion().run('u1');

    expect(cloud.isEmpty, isTrue);
    expect(log.sublist(log.length - 3), ['user document', 'login', 'phone u1']);
    expect(log.where((e) => e == 'cloud'), hasLength(5));
  });

  test('T3: offline, nothing is deleted', () async {
    cloud.offline = true;

    await expectLater(deletion().run('u1'), throwsException);
    expect(log, isEmpty);
  });

  test('T4: more documents than one batch', () async {
    cloud.docs['tasks'] = {for (var i = 0; i < 1201; i++) 'task-$i'};

    await deletion().run('u1');
    expect(cloud.isEmpty, isTrue);
  });

  test('T5: a document written during the deletion is removed too', () async {
    cloud.afterSweep = () => cloud.docs['tasks']!.add('late');

    await deletion().run('u1');
    expect(cloud.afterSweep, isNull, reason: 'the late write happened');
    expect(cloud.isEmpty, isTrue);
  });

  test('T6: a cloud failure keeps the login and the phone data', () async {
    cloud.failDelete = true;

    await expectLater(deletion().run('u1'), throwsException);
    expect(log, isEmpty);
    expect(cloud.userDocument, isTrue);
  });

  test('T7: a login failure keeps the phone data and can be retried', () async {
    await expectLater(
      deletion(deleteLogin: () async => throw Exception('network')).run('u1'),
      throwsException,
    );
    expect(log, isNot(contains('phone u1')));

    await deletion().run('u1');
    expect(log.sublist(log.length - 2), ['login', 'phone u1']);
  });

  test('T8: personal data leaves the phone, settings and guest data stay',
      () async {
    Map<String, dynamic> task(String id, {String? owner}) => {
          'id': id,
          'title': id,
          'createdAt': DateTime(2026).toIso8601String(),
          if (owner != null) 'syncOwner': owner,
        };
    SharedPreferences.setMockInitialValues({
      'language': 'ar',
      'theme_mode': 'dark',
      'calculation_method': 'UmmAlQura',
      'manual_city_name': 'Cairo',
      'guest_prayer_records': '[]',
      'first_launch': false,
      'task_reminder_minutes': 30,
      'task_streak_count': 4,
      'azkar_state': '{}',
      'quran_bookmarks': '[]',
      'quran_reading_progress': '{}',
      'custom_dhikr_presets': '[]',
      'wird_marker': '{}',
      'wird_settings': '{}',
      'task_snoozed_until_t1': 5,
      'guest_tasks': jsonEncode([task('guest'), task('mine', owner: 'u1')]),
    });
    final steps = <String>[];

    await clearAccountFromPhone(
      'u1',
      stopAlarms: () async => throw Exception('one failed step'),
      clearPrayerStatuses: () async => steps.add('statuses'),
      clearTaskWidgets: () async => steps.add('widgets'),
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {
      'language',
      'theme_mode',
      'calculation_method',
      'manual_city_name',
      'guest_prayer_records',
      'first_launch',
      'task_reminder_minutes',
      'guest_tasks',
    });
    final left = jsonDecode(prefs.getString('guest_tasks')!) as List;
    expect(left.map((t) => (t as Map)['id']), ['guest']);
    expect(steps, ['statuses', 'widgets']);
  });

  test('T9: every subcollection in the contract is deleted', () {
    final contract =
        File('.project-docs/contracts/firestore-paths.md').readAsStringSync();
    final documented = RegExp(r'^\| `users/\{uid\}/([a-z_]+)/', multiLine: true)
        .allMatches(contract)
        .map((m) => m.group(1))
        .toSet();

    expect(documented, isNotEmpty);
    expect(accountCollections.toSet(), documented);
  });
}
