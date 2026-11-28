import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Source-text test for F51o phase P1 (docs/designs/fix-f51o.md): widget
/// display fixes in PrayerWidgets.kt and TasksWidget.kt.
void main() {
  const dir = 'android/app/src/main/kotlin/com/aura/hala';
  String kt(String file) =>
      File('$dir/$file').readAsStringSync().replaceAll('\r\n', '\n');
  int count(String s, String needle) => needle.allMatches(s).length;

  test('T1: PrayerWidgets treats the amoled theme as dark', () {
    final s = kt('PrayerWidgets.kt');
    expect(s, contains('"dark", "amoled" -> true'));
    expect(s, isNot(contains('"dark" -> true\n            "light" -> false')),
        reason: 'the old dark/light-only mapping must be gone');
  });

  test('T2: both TasksWidget theme resolvers treat amoled as dark', () {
    final s = kt('TasksWidget.kt');
    expect(count(s, '"dark", "amoled" -> true'), 2,
        reason: 'TasksWidget.resolveDark and NextTaskWidget.updateAppWidget');
    expect(s, isNot(contains('"dark" -> true; "light" -> false')),
        reason: 'the old dark/light-only mapping must be gone');
  });

  test('T3: NextTaskWidget opens the Tasks tab when the task id is empty', () {
    final s = kt('TasksWidget.kt');
    final tap = s.indexOf(
        'if (taskId.isNotEmpty()) {\n                val completeIntent');
    expect(tap, isNot(-1), reason: 'tap-to-complete block must still exist');
    final noTasks = s.indexOf('Fallback click', tap);
    // The block between tap-to-complete and the "no tasks" branch must hold an
    // else that sets the Tasks-tab (index 3) launch intent.
    final between = s.substring(tap, noTasks);
    expect(between, contains('} else {'),
        reason: 'empty-id else branch missing');
    expect(between, contains('"widget_target_tab", 3'),
        reason: 'empty-id branch must open the Tasks tab');
    expect(between, contains('appWidgetId + 1000'),
        reason: 'request code stays appWidgetId + 1000');
  });

  test('T4: past prayers use the past dot', () {
    final s = kt('PrayerWidgets.kt');
    expect(s, contains('isPast -> dotPast'));
    expect(s, isNot(contains('isPast -> dotNow')));
  });

  test('T5: widget day and month names are formatted in English', () {
    final s = kt('PrayerWidgets.kt');
    expect(s, contains('SimpleDateFormat("EEEE", Locale.ENGLISH)'));
    expect(s, contains('SimpleDateFormat("MMM", Locale.ENGLISH)'));
    expect(s, isNot(contains('DateFormat.format("EEEE"')),
        reason: 'device-locale day name must be gone');
    expect(s, isNot(contains('DateFormat.format("MMM"')),
        reason: 'device-locale month name must be gone');
    expect(s, contains('import java.text.SimpleDateFormat'));
    expect(s, contains('import java.util.Locale'));
  });
}
