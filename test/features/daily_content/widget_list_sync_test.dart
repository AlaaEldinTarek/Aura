import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Source-text test for F51o phase P2 (docs/designs/fix-f51o.md): the daily
/// content widget (Kotlin) must show the same item as the app (Dart) on the
/// same day, so the two lists must stay identical and use the same index.
void main() {
  const dartFile = 'lib/core/services/daily_content_service.dart';
  const ktFile =
      'android/app/src/main/kotlin/com/aura/hala/DailyContentWidget.kt';

  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  List<List<String>> dartItems() => RegExp(
        r"type: DailyContentType\.(\w+),\s*arabic: '([^']*)',\s*"
        r"translation: '([^']*)',\s*source: '([^']*)',",
      )
          .allMatches(read(dartFile))
          .map((m) => [m[1]!, m[2]!, m[3]!, m[4]!])
          .toList();

  List<List<String>> ktItems() =>
      RegExp(r'ContentItem\("(\w+)", "([^"]*)", "([^"]*)", "([^"]*)"\)')
          .allMatches(read(ktFile))
          .map((m) => [m[1]!, m[2]!, m[3]!, m[4]!])
          .toList();

  test('T1: both lists have the same, non-trivial size', () {
    expect(dartItems().length, greaterThan(10));
    expect(ktItems().length, dartItems().length);
  });

  test('T2: Kotlin list equals the Dart list (type, Arabic, text, source)', () {
    final dart = dartItems();
    final kt = ktItems();
    for (var i = 0; i < dart.length; i++) {
      expect(kt[i], dart[i], reason: 'item $i differs between Kotlin and Dart');
    }
  });

  test('T3: Kotlin uses the 0-based day of year like Dart', () {
    final kt = read(ktFile);
    expect(
      kt,
      contains('Calendar.getInstance().get(Calendar.DAY_OF_YEAR) - 1'),
    );
    expect(read(dartFile), contains('.difference(DateTime(date.year, 1, 1))'),
        reason: 'Dart index is still 0-based (days since 1 January)');
  });
}
