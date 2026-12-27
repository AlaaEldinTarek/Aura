import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// F52o P1: the dead PrayerTimesNotifier.updateNextPrayer was removed.
void main() {
  final src = File('lib/core/providers/prayer_times_provider.dart').readAsStringSync();

  test('T1: the notifier no longer defines updateNextPrayer', () {
    expect(src, isNot(contains('Future<void> updateNextPrayer()')));
  });

  test('T2: the live replacements are still there', () {
    expect(src, contains('void _quickUpdateNextPrayer()'));
    expect(src, contains('latitude: locationData.latitude'));
    expect(src, contains('DesktopTrayService.instance.updateNextPrayer('));
  });
}
