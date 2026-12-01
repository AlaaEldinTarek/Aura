import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// A34-1 (docs/designs/fix-a34-ui.md): the collapsed prayer notification uses
/// a compact layout. The expanded layouts are ~100 dp tall and a collapsed
/// custom view gets ~64 dp, so One UI cut the prayer name in half.
void main() {
  const kotlin = 'android/app/src/main/kotlin/com/aura/hala';
  const layouts = 'android/app/src/main/res/layout';

  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  const names = [
    'notification_collapsed',
    'notification_collapsed_rtl',
    'notification_collapsed_dark',
    'notification_collapsed_dark_rtl',
  ];

  for (final n in names) {
    test('$n.xml has app name, both logos, title and time (no "until" row)',
        () {
      final x = read('$layouts/$n.xml');
      // The collapsed card repeats the expanded card's app name and logo (owner request).
      for (final id in [
        'notification_small_icon',
        'notification_header',
        'notification_logo',
        'notification_title',
        'notification_time',
      ]) {
        expect(x, contains('@+id/$id'), reason: '$n: $id');
      }
      // The service never fills this on the collapsed view, so it must not exist there.
      expect(x, isNot(contains('notification_until')));
      expect(x, contains('android:maxLines="1"'));
    });
  }

  test('rtl variants set rtl direction; ltr variants do not', () {
    for (final n in names) {
      final x = read('$layouts/$n.xml');
      expect(x.contains('android:layoutDirection="rtl"'), n.endsWith('_rtl'),
          reason: n);
    }
  });

  test(
      'every setCustomContentView in PrayerForegroundService is the collapsed view',
      () {
    final s = read('$kotlin/PrayerForegroundService.kt');
    final small =
        RegExp(r'\.setCustomContentView\(([^\n]*)\)\n').allMatches(s).toList();
    expect(small.length, 4);
    for (final m in small) {
      expect(m.group(1), startsWith('buildCollapsedView('));
    }
    // The expanded view is still the full one at every site.
    expect(
        RegExp(r'\.setCustomBigContentView\(contentView\)')
            .allMatches(s)
            .length,
        4);
  });

  test('notification id 9999 and channel are untouched', () {
    final s = read('$kotlin/PrayerForegroundService.kt');
    expect(s, contains('prayer_foreground_channel_v4'));
    expect(s, contains('9999'));
  });
}
