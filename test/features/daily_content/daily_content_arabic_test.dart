import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:aura_app/core/services/daily_content_service.dart';

/// F43a phase P1 (docs/designs/fix-f43a.md): every daily item carries an
/// Arabic meaning and an Arabic source, and the Arabic UI shows them.
void main() {
  const dartFile = 'lib/core/services/daily_content_service.dart';
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  final items = RegExp(
    r"translation: '([^']*)',\s*source: '([^']*)',\s*"
    r"translationAr:\s*'([^']*)',\s*sourceAr:\s*'([^']*)',",
  )
      .allMatches(read(dartFile))
      .map((m) => [m[1]!, m[2]!, m[3]!, m[4]!])
      .toList();

  final latin = RegExp(r'[A-Za-z]');
  final digit = RegExp(r'[0-9٠-٩]');

  test('T1: all 20 items have an Arabic meaning and source', () {
    expect(items.length, 20);
    for (final i in items) {
      expect(i[2].trim(), isNotEmpty, reason: 'translationAr of ${i[1]}');
      expect(i[3].trim(), isNotEmpty, reason: 'sourceAr of ${i[1]}');
    }
  });

  test('T2: the Arabic fields are not the English text', () {
    for (final i in items) {
      expect(i[2], isNot(i[0]));
      expect(i[3], isNot(i[1]));
    }
  });

  test(
      'T3: sourceAr has no Latin letters, translationAr has no letters or digits',
      () {
    for (final i in items) {
      expect(latin.hasMatch(i[3]), isFalse, reason: 'sourceAr ${i[3]}');
      expect(latin.hasMatch(i[2]), isFalse, reason: 'translationAr ${i[2]}');
      expect(digit.hasMatch(i[2]), isFalse, reason: 'translationAr ${i[2]}');
    }
  });

  test('T4: sourceAr keeps Western digits (formatted when shown)', () {
    for (final i in items) {
      expect(RegExp(r'[٠-٩]').hasMatch(i[3]), isFalse, reason: i[3]);
    }
  });

  test('T5: getToday() returns an item with the Arabic fields set', () {
    final c = DailyContentService.instance.getToday();
    expect(c.translationAr, isNotEmpty);
    expect(c.sourceAr, isNotEmpty);
  });

  test('T6: screen and home card pick the Arabic fields only in Arabic mode',
      () {
    for (final f in [
      'lib/features/daily_content/daily_content_screen.dart',
      'lib/features/home/home_screen.dart',
    ]) {
      final s = read(f);
      expect(
          s, contains('isArabic ? content.translationAr : content.translation'),
          reason: f);
      expect(
          RegExp(r'NumberFormatter\.withArabicNumerals\(\s*content\.sourceAr\)')
              .hasMatch(s),
          isTrue,
          reason: f);
      expect(s, contains(': content.source,'), reason: f);
    }
  });
}
