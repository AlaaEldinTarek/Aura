import 'package:aura_app/core/models/prayer_time.dart';
import 'package:aura_app/features/main/untracked_prayers_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

final _t = DateTime(2026, 12, 1, 12);

PrayerTime _p(String name, String nameAr) =>
    PrayerTime(name: name, nameAr: nameAr, time: _t);

final _five = [
  _p('Fajr', 'الفجر'),
  _p('Zuhr', 'الظهر'),
  _p('Asr', 'العصر'),
  _p('Maghrib', 'المغرب'),
  _p('Isha', 'العشاء'),
];

/// Opens the sheet the way MainWrapperScreen does. The surface is 600 wide:
/// flutter_test draws text in the square Ahem font, which is far wider than
/// the real fonts, so row widths at 360 dp can only be judged on a device.
Future<void> _openSheet(
  WidgetTester tester, {
  required Locale locale,
  required List<PrayerTime> prayers,
  required Future<void> Function(String, String) onRecord,
  required VoidCallback onAllHandled,
  double height = 760,
  double textScale = 1.0,
  EdgeInsets viewPadding = EdgeInsets.zero,
}) async {
  tester.view.physicalSize = Size(600, height);
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = FakeViewPadding(bottom: viewPadding.bottom);
  tester.view.viewPadding = FakeViewPadding(bottom: viewPadding.bottom);
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: child!,
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              builder: (_) => UntrackedPrayersSheet(
                prayers: prayers,
                onRecord: onRecord,
                onAllHandled: onAllHandled,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('UntrackedPrayersSheet behavior', () {
    testWidgets('tapping a status records it once and removes the row',
        (tester) async {
      final calls = <(String, String)>[];
      await _openSheet(
        tester,
        locale: const Locale('en'),
        prayers: _five,
        onRecord: (n, s) async => calls.add((n, s)),
        onAllHandled: () {},
      );

      expect(find.text('Zuhr'), findsOneWidget);
      // Rows are in order; the second row's "Late" button is the second one.
      await tester.tap(find.text('Late').at(1));
      await tester.pumpAndSettle();

      expect(calls, [('Zuhr', 'late')]);
      expect(find.text('Zuhr'), findsNothing);
      expect(find.text('Fajr'), findsOneWidget);
    });

    testWidgets('handling the last prayer closes the sheet and calls back',
        (tester) async {
      var allHandled = 0;
      final calls = <(String, String)>[];
      await _openSheet(
        tester,
        locale: const Locale('en'),
        prayers: [_p('Isha', 'العشاء')],
        onRecord: (n, s) async => calls.add((n, s)),
        onAllHandled: () => allHandled++,
      );

      await tester.tap(find.text('On Time'));
      await tester.pumpAndSettle();

      expect(calls, [('Isha', 'on_time')]);
      expect(allHandled, 1);
      expect(find.text('Untracked Prayers'), findsNothing);
    });

    testWidgets('Later closes the sheet without recording', (tester) async {
      var recorded = 0;
      var allHandled = 0;
      await _openSheet(
        tester,
        locale: const Locale('ar'),
        prayers: _five,
        onRecord: (n, s) async => recorded++,
        onAllHandled: () => allHandled++,
      );

      expect(find.text('صلوات لم تُسجَّل'), findsOneWidget);
      await tester.tap(find.text('لاحقاً'));
      await tester.pumpAndSettle();

      expect(recorded, 0);
      expect(allHandled, 0);
      expect(find.text('صلوات لم تُسجَّل'), findsNothing);
    });

    testWidgets('missed uses the missed status string', (tester) async {
      final calls = <(String, String)>[];
      await _openSheet(
        tester,
        locale: const Locale('en'),
        prayers: [_p('Asr', 'العصر'), _p('Isha', 'العشاء')],
        onRecord: (n, s) async => calls.add((n, s)),
        onAllHandled: () {},
      );
      await tester.tap(find.text('Missed').first);
      await tester.pumpAndSettle();
      expect(calls, [('Asr', 'missed')]);
    });
  });

  group('UntrackedPrayersSheet layout (A34-2)', () {
    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets(
          'Later sits at least 32 dp above a 48 dp navigation bar '
          '(${locale.languageCode})', (tester) async {
        await _openSheet(
          tester,
          locale: locale,
          prayers: [_p('Isha', 'العشاء')],
          onRecord: (n, s) async {},
          onAllHandled: () {},
          viewPadding: const EdgeInsets.only(bottom: 48),
        );

        final later = find.widgetWithText(
            TextButton, locale.languageCode == 'ar' ? 'لاحقاً' : 'Later');
        final bottom = tester.getBottomLeft(later).dy;
        expect(bottom, lessThanOrEqualTo(760 - 48 - 32 + 0.5));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('without a navigation bar the 32 dp bottom padding is kept',
        (tester) async {
      await _openSheet(
        tester,
        locale: const Locale('en'),
        prayers: [_p('Isha', 'العشاء')],
        onRecord: (n, s) async {},
        onAllHandled: () {},
      );
      final bottom =
          tester.getBottomLeft(find.widgetWithText(TextButton, 'Later')).dy;
      expect(bottom, closeTo(760 - 32, 0.5));
    });

    testWidgets(
        'five prayers at text scale 1.3 on a short screen scroll, '
        'do not overflow, and Later stays reachable', (tester) async {
      await _openSheet(
        tester,
        locale: const Locale('en'),
        prayers: _five,
        onRecord: (n, s) async {},
        onAllHandled: () {},
        height: 420,
        textScale: 1.3,
        viewPadding: const EdgeInsets.only(bottom: 48),
      );

      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.widgetWithText(TextButton, 'Later'),
        100,
        scrollable: find.descendant(
          of: find.byType(UntrackedPrayersSheet),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.widgetWithText(TextButton, 'Later'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
