import 'dart:math';
import 'package:aura_app/core/theme/app_theme.dart';
import 'package:aura_app/core/widgets/aura_alert.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

Future<BuildContext> _host(
  WidgetTester tester, {
  ThemeData? theme,
  TextDirection direction = TextDirection.ltr,
  double textScale = 1,
  Size size = const Size(400, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: Directionality(textDirection: direction, child: child!),
    ),
    home: const Scaffold(body: SizedBox.expand()),
  ));
  return tester.element(find.byType(Scaffold));
}

void main() {
  setUpAll(AuraAlert.attachBackHandler);
  tearDown(AuraAlert.clear);

  testWidgets('centered, one button, dismissed by it', (tester) async {
    final context = await _host(tester);
    final result = AuraAlert.show(context, message: 'saved');
    await tester.pumpAndSettle();

    expect(tester.getCenter(find.text('saved')).dx, closeTo(200, 1));
    final card = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first;
    expect(tester.getCenter(card).dy, closeTo(400, 2));
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.text('ok'));
    await tester.pumpAndSettle();
    expect(find.text('saved'), findsNothing);
    expect(await result, isFalse);
  });

  testWidgets('one at a time, in order; identical repeats collapse',
      (tester) async {
    final context = await _host(tester);
    AuraAlert.show(context, message: 'first');
    AuraAlert.show(context, message: 'first');
    AuraAlert.show(context, message: 'second');
    await tester.pumpAndSettle();
    expect(find.text('first'), findsOneWidget);
    expect(find.text('second'), findsNothing);

    await tester.tap(find.text('ok'));
    await tester.pumpAndSettle();
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);
  });

  for (final accept in [true, false]) {
    testWidgets('action runs only when chosen (chosen: $accept)',
        (tester) async {
      final context = await _host(tester);
      var runs = 0;
      final result = AuraAlert.show(context,
          message: 'deleted', actionLabel: 'Undo', onAction: () => runs++);
      await tester.pumpAndSettle();
      await tester.tap(find.text(accept ? 'Undo' : 'close'));
      await tester.pumpAndSettle();
      expect(runs, accept ? 1 : 0);
      expect(await result, accept);
    });
  }

  testWidgets('success closes itself after 2 seconds, timed from when shown',
      (tester) async {
    final context = await _host(tester);
    AuraAlert.show(context, message: 'first', kind: AuraAlertKind.success);
    AuraAlert.show(context, message: 'second', kind: AuraAlertKind.success);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1900));
    expect(find.text('first'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1900));
    expect(find.text('second'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('second'), findsNothing);
  });

  for (final (name, kind, action, autoClose, stays) in [
    ('error', AuraAlertKind.error, null, null, true),
    ('info', AuraAlertKind.info, null, null, true),
    ('success with an action', AuraAlertKind.success, 'Undo', null, true),
    ('asked to, but has an action', AuraAlertKind.info, 'Undo', true, true),
    ('confirmation asked to close', AuraAlertKind.warning, null, true, false),
  ]) {
    testWidgets('after 5 seconds, $name stays: $stays', (tester) async {
      final context = await _host(tester);
      AuraAlert.show(context,
          message: 'note',
          kind: kind,
          actionLabel: action,
          autoClose: autoClose);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(find.text('note'), stays ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('a tap outside closes without running the action',
      (tester) async {
    final context = await _host(tester);
    var runs = 0;
    AuraAlert.show(context,
        message: 'deleted', actionLabel: 'Undo', onAction: () => runs++);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('deleted'), findsNothing);
    expect(runs, 0);
  });

  testWidgets('back closes the alert first and leaves the page',
      (tester) async {
    final context = await _host(tester);
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const Scaffold(body: Text('second page'))));
    await tester.pumpAndSettle();
    var backs = 0;
    AuraAlert.show(context, message: 'hello', onBack: () => backs++);
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('hello'), findsNothing);
    expect(find.text('second page'), findsOneWidget);
    expect(backs, 1);
  });

  testWidgets('survives the screen being popped or replaced right after',
      (tester) async {
    final context = await _host(tester);
    final navigator = Navigator.of(context);
    navigator.push(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('form'))));
    await tester.pumpAndSettle();

    AuraAlert.show(tester.element(find.text('form')), message: 'task added');
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('form'), findsNothing);
    expect(find.text('task added'), findsOneWidget);

    navigator.pushReplacement(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('next'))));
    await tester.pumpAndSettle();
    expect(find.text('next'), findsOneWidget);
    expect(find.text('task added'), findsOneWidget);
    await tester.tap(find.text('ok'));
    await tester.pumpAndSettle();
    expect(find.text('next'), findsOneWidget);
  });

  testWidgets('stale alerts are dropped, shown or still waiting',
      (tester) async {
    final context = await _host(tester);
    var account = 'a';
    var runs = 0;
    AuraAlert.show(context,
        message: 'visible',
        actionLabel: 'Retry',
        onAction: () => runs++,
        isValid: () => account == 'a');
    AuraAlert.show(context, message: 'waiting', isValid: () => account == 'a');
    AuraAlert.show(context, message: 'for everyone');
    await tester.pumpAndSettle();
    expect(find.text('visible'), findsOneWidget);

    account = 'b';
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('visible'), findsNothing);
    expect(find.text('waiting'), findsNothing);
    expect(find.text('for everyone'), findsOneWidget);
    expect(runs, 0);
  });

  testWidgets('same tag replaces the older alert', (tester) async {
    final context = await _host(tester);
    AuraAlert.show(context, message: 'moved 8', tag: 't', actionLabel: 'Undo');
    AuraAlert.show(context, message: 'moved 11', tag: 't', actionLabel: 'Undo');
    await tester.pumpAndSettle();
    expect(find.text('moved 8'), findsNothing);
    expect(find.text('moved 11'), findsOneWidget);
  });

  testWidgets('a queued dialog waits, and messages wait for it',
      (tester) async {
    final context = await _host(tester);
    AuraAlert.show(context, message: 'first');
    final answer = AuraAlert.dialog<bool>(context,
        builder: (ctx) => AlertDialog(actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Sync now')),
            ]));
    AuraAlert.show(context, message: 'after');
    await tester.pumpAndSettle();
    expect(find.text('Sync now'), findsNothing);

    await tester.tap(find.text('ok'));
    await tester.pumpAndSettle();
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('after'), findsNothing);

    await tester.tap(find.text('Sync now'));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
    expect(find.text('after'), findsOneWidget);
  });

  testWidgets('a queued dialog closes when it goes stale', (tester) async {
    final context = await _host(tester);
    var live = true;
    final answer = AuraAlert.dialog<bool>(context,
        isValid: () => live,
        builder: (_) => const AlertDialog(content: Text('question')));
    await tester.pumpAndSettle();
    live = false;
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('question'), findsNothing);
    expect(await answer, isNull);
  });

  testWidgets('Arabic, large text, narrow screen: no overflow', (tester) async {
    final context = await _host(tester,
        direction: TextDirection.rtl, textScale: 2, size: const Size(320, 480));
    AuraAlert.show(context,
        kind: AuraAlertKind.error,
        message: 'تعذّر الرفع. مهامك محفوظة على هذا الجهاز. ' * 4,
        actionLabel: 'إعادة المحاولة');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
  });

  final themes = {
    'light': AppTheme.lightTheme,
    'dark': AppTheme.darkTheme,
    'amoled': AppTheme.amoledTheme,
    'dynamic light': AppTheme.buildDynamicLightTheme(
        ColorScheme.fromSeed(seedColor: Colors.teal)),
    'dynamic dark': AppTheme.buildDynamicDarkTheme(ColorScheme.fromSeed(
        seedColor: Colors.teal, brightness: Brightness.dark)),
  };
  for (final MapEntry(key: name, value: theme) in themes.entries) {
    testWidgets('$name: theme colors, readable text and button',
        (tester) async {
      final context = await _host(tester, theme: theme);
      AuraAlert.show(context, message: 'hello', actionLabel: 'Retry');
      await tester.pumpAndSettle();
      final scheme = theme.colorScheme;
      final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
      expect(dialog.backgroundColor, scheme.surface);
      expect(_contrast(scheme.onSurface, scheme.surface),
          greaterThanOrEqualTo(4.5));
      final style =
          tester.widget<FilledButton>(find.byType(FilledButton)).style!;
      expect(
          _contrast(style.foregroundColor!.resolve({})!,
              style.backgroundColor!.resolve({})!),
          greaterThanOrEqualTo(4.5));
    });
  }
}
