import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Source-text test for F51o phase P2 (docs/designs/fix-f51o.md) and F43a phase
/// P2 (docs/designs/fix-f43a.md): the daily content widget (Kotlin) must show
/// the same item as the app (Dart) on the same day, so the two lists (English
/// and Arabic fields) must stay identical and use the same index, and the
/// widget must pick the Arabic fields only in Arabic mode.
void main() {
  const dartFile = 'lib/core/services/daily_content_service.dart';
  const ktFile =
      'android/app/src/main/kotlin/com/aura/hala/DailyContentWidget.kt';

  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  List<List<String>> dartItems() => RegExp(
        r"type: DailyContentType\.(\w+),\s*arabic: '([^']*)',\s*"
        r"translation: '([^']*)',\s*source: '([^']*)',\s*"
        r"translationAr:\s*'([^']*)',\s*sourceAr:\s*'([^']*)',",
      )
          .allMatches(read(dartFile))
          .map((m) => [m[1]!, m[2]!, m[3]!, m[4]!, m[5]!, m[6]!])
          .toList();

  List<List<String>> ktItems() =>
      RegExp(r'ContentItem\("(\w+)", "([^"]*)", "([^"]*)", "([^"]*)", '
              r'"([^"]*)", "([^"]*)"\)')
          .allMatches(read(ktFile))
          .map((m) => [m[1]!, m[2]!, m[3]!, m[4]!, m[5]!, m[6]!])
          .toList();

  test('T1: both lists have the same, non-trivial size', () {
    expect(dartItems().length, greaterThan(10));
    expect(ktItems().length, dartItems().length);
  });

  test(
      'T2: Kotlin list equals the Dart list (type, Arabic, English and Arabic text and source)',
      () {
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

  test('T4: the widget shows the Arabic fields only in Arabic mode', () {
    final kt = read(ktFile);
    expect(
      kt,
      contains('if (isArabic) toArabicDigits(item.sourceAr) else item.source)'),
    );
    expect(
      kt,
      contains('if (isArabic) item.translationAr else item.translation)'),
    );
    expect(kt, contains('"٠١٢٣٤٥٦٧٨٩"'),
        reason: 'source digits are converted to Arabic-Indic in Arabic mode');
  });
}
