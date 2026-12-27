import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// F47g count phase: the read counter must be debug-only and must not change
// any query. Remove with the F47g fix.
void main() {
  final helper = File('lib/core/utils/firestore_read_log.dart').readAsStringSync();

  test('T1: the helper only logs under kDebugMode', () {
    expect(helper, contains('if (kDebugMode) debugPrint('));
    // Every debugPrint is on a guarded line.
    final lines = helper.split('\n').where((l) => l.contains('debugPrint('));
    for (final l in lines) {
      expect(l, contains('kDebugMode'));
    }
  });

  test('T2: the measured services call the helper', () {
    for (final f in [
      'lib/core/services/prayer_tracking_service.dart',
      'lib/core/services/achievement_service.dart',
      'lib/core/services/dhikr_service.dart',
      'lib/core/services/task_service.dart',
    ]) {
      expect(File(f).readAsStringSync(), contains('FirestoreReadLog.note('), reason: f);
    }
    expect(File('lib/features/profile/profile_screen.dart').readAsStringSync(),
        contains("FirestoreReadLog.start('_loadProfileStats')"));
    expect(File('lib/core/services/achievement_service.dart').readAsStringSync(),
        contains("FirestoreReadLog.start('checkAndAward')"));
  });
}
