import 'dart:io';

import 'package:aura_app/core/models/azkar.dart';
import 'package:flutter_test/flutter_test.dart';

// F42d: AzkarState.totalSessions was removed (written, never read).
void main() {
  const today = '2026-12-06';

  group('AzkarState (F42d)', () {
    test('T1: legacy JSON with totalSessions loads and the key is ignored', () {
      final legacy = {
        'completedMorning': ['m1', 'm2'],
        'completedEvening': ['e1'],
        'dateKey': today,
        'streakCount': 4,
        'totalSessions': 7,
      };
      final withKey = AzkarState.fromJson(legacy, today);
      final without = AzkarState.fromJson(
        Map<String, dynamic>.from(legacy)..remove('totalSessions'),
        today,
      );
      expect(withKey.completedMorning, {'m1', 'm2'});
      expect(withKey.completedEvening, {'e1'});
      expect(withKey.streakCount, 4);
      expect(withKey.dateKey, today);
      expect(withKey.toJson(), without.toJson());
    });

    test('T2: toJson has the four remaining keys and no totalSessions', () {
      final json = AzkarState.empty().toJson();
      expect(json.keys.toSet(), {
        'completedMorning',
        'completedEvening',
        'dateKey',
        'streakCount',
      });
    });

    test('T3: copyWith keeps other fields; empty() has streak 0', () {
      final s = AzkarState.fromJson({
        'completedMorning': ['m1'],
        'dateKey': today,
        'streakCount': 2,
      }, today);
      final c = s.copyWith(streakCount: 3);
      expect(c.streakCount, 3);
      expect(c.completedMorning, {'m1'});
      expect(c.dateKey, today);
      expect(AzkarState.empty().streakCount, 0);
    });

    test('T4: provider source has no totalSessions and keeps the streak logic', () {
      final provider = File('lib/core/providers/azkar_provider.dart').readAsStringSync();
      expect(provider, isNot(contains('totalSessions')));
      expect(provider, contains('streakCount: state.streakCount'));
      expect(provider, contains('_kStreakDateKey, today'));
    });
  });
}
