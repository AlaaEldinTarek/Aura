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
    test('$n.xml is one row: app name, logo, title and time (no small icon, no "until" row)',
        () {
      final x = read('$layouts/$n.xml');
      // One row (23d7e7e): label first, name in the middle, countdown last. The
      // separate small icon was dropped; the logo stays.
      for (final id in [
        'notification_header',
        'notification_logo',
        'notification_title',
        'notification_time',
      ]) {
        expect(x, contains('@+id/$id'), reason: '$n: $id');
      }
      // The service never fills this on the collapsed view, so it must not exist there.
      expect(x, isNot(contains('notification_until')));
      expect(x, isNot(contains('@+id/notification_small_icon')));
      expect(x, contains('android:maxLines="1"'));
    });
  }

  test(
      'the rtl variants are a fixed right-to-left order (ltr direction, time at the left end); '
      'the ltr variants have no direction attribute', () {
    for (final n in names) {
      final x = read('$layouts/$n.xml');
      // The system's RTL handling was not applied on the first post, so the
      // rtl variants no longer use layoutDirection="rtl".
      expect(x.contains('android:layoutDirection="rtl"'), isFalse, reason: n);
      expect(x.contains('android:layoutDirection="ltr"'), n.endsWith('_rtl'),
          reason: n);
      if (n.endsWith('_rtl')) {
        final time = RegExp(
                r'<TextView\s+android:id="@\+id/notification_time".*?/>',
                dotAll: true)
            .firstMatch(x)!
            .group(0)!;
        expect(time, contains('android:gravity="left"'), reason: n);
      }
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
      final arg = m.group(1)!;
      if (arg.startsWith('buildCollapsedView(')) continue;
      // The merged Aura card picks between the compact Next Prayer view and
      // a featured azkar/check/Jumu'ah/summary row (ac8b5ff).
      if (arg == 'collapsedView') continue;
      // Or a variable that was built by buildCollapsedView(...).
      expect(
          RegExp('val $arg = buildCollapsedView\\(').hasMatch(s), isTrue,
          reason: arg);
    }
    // The expanded view is the same compact card, except while the vibration
    // buttons show (only the full layout holds them). The merged Aura card
    // builds it once into `bigView` (via bigViewFor) and sets that.
    expect(
        RegExp(r'\.setCustomBigContentView\(bigViewFor\(\w+, contentView\)\)')
            .allMatches(s)
            .length,
        3);
    expect(
        RegExp(r'\.setCustomBigContentView\(bigView\)').allMatches(s).length,
        1);
    expect(s, contains('var bigView = bigViewFor(compactView, contentView)'));
    expect(s, contains('private fun bigViewFor('));
  });

  test('notification id 9999 and channel are untouched', () {
    final s = read('$kotlin/PrayerForegroundService.kt');
    expect(s, contains('prayer_foreground_channel_v4'));
    expect(s, contains('9999'));
  });
}
