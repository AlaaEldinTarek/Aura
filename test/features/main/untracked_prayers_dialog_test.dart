import 'dart:convert';
import 'dart:io';
import 'package:aura_app/core/models/prayer_time.dart';
import 'package:aura_app/core/theme/app_theme.dart';
import 'package:aura_app/features/main/untracked_prayers_dialog.dart';
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _strings(String lang) =>
    jsonDecode(File('assets/translations/$lang.json').readAsStringSync())
        as Map<String, dynamic>;

PrayerTime _prayer(String name, String nameAr, int hour, int minute) =>
    PrayerTime(
        name: name, nameAr: nameAr, time: DateTime(2026, 12, 26, hour, minute));

final _prayers = [
  _prayer('Fajr', 'الفجر', 5, 14),
  _prayer('Zuhr', 'الظهر', 11, 58),
  _prayer('Asr', 'العصر', 14, 47),
];

Future<void> _open(
  WidgetTester tester, {
  required List<(String, String)> recorded,
  required VoidCallback onAllDone,
  String lang = 'en',
  Size size = const Size(400, 800),
  double textScale = 1,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  Localization.load(Locale(lang), translations: Translations(_strings(lang)));
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme ?? AppTheme.darkTheme,
    locale: Locale(lang),
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => UntrackedPrayersDialog(
              prayers: _prayers,
              onRecord: (p, s) async => recorded.add((p.name, s)),
              onAllDone: onAllDone,
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('each answer records once and folds its card; last one closes',
      (tester) async {
    final en = _strings('en');
    final recorded = <(String, String)>[];
    var allDone = 0;
    await _open(tester, recorded: recorded, onAllDone: () => allDone++);

    for (final key in [
      'untracked_status_on_time',
      'untracked_status_late',
      'untracked_status_missed'
    ]) {
      // The first card left is the next unanswered prayer.
      await tester.tap(find.text(en[key] as String).first);
      await tester.pumpAndSettle();
    }

    expect(
        recorded, [('Fajr', 'on_time'), ('Zuhr', 'late'), ('Asr', 'missed')]);
    expect(find.byType(UntrackedPrayersDialog), findsNothing);
    expect(allDone, 1);
  });

  testWidgets('Later closes without recording', (tester) async {
    final recorded = <(String, String)>[];
    var allDone = 0;
    await _open(tester, recorded: recorded, onAllDone: () => allDone++);
    await tester
        .tap(find.text(_strings('en')['prayer_status_later_label'] as String));
    await tester.pumpAndSettle();
    expect(find.byType(UntrackedPrayersDialog), findsNothing);
    expect(recorded, isEmpty);
    expect(allDone, 0);
  });

  testWidgets('Later stays above a navigation bar (A34-2)', (tester) async {
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    await _open(tester,
        recorded: [], onAllDone: () {}, size: const Size(360, 560));
    final later = find.widgetWithText(
        TextButton, _strings('en')['prayer_status_later_label'] as String);
    expect(tester.getBottomLeft(later).dy, lessThanOrEqualTo(560 - 48));
    expect(tester.takeException(), isNull);
  });
  testWidgets('Later stays in reach on a short screen', (tester) async {
    await _open(tester,
        recorded: [], onAllDone: () {}, size: const Size(360, 560));
    final later =
        find.text(_strings('en')['prayer_status_later_label'] as String);
    expect(later.hitTestable(), findsOneWidget);
  });

  for (final lang in ['en', 'ar']) {
    testWidgets('$lang: large text on a narrow screen does not overflow',
        (tester) async {
      await _open(tester,
          recorded: [],
          onAllDone: () {},
          lang: lang,
          size: const Size(320, 560),
          textScale: 2,
          theme: AppTheme.lightTheme);
      expect(tester.takeException(), isNull);
    });
  }
}
