import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aura_app/core/services/auth_service.dart';
import 'package:aura_app/features/profile/delete_account_dialog.dart';
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _strings(String lang) =>
    jsonDecode(File('assets/translations/$lang.json').readAsStringSync())
        as Map<String, dynamic>;

Future<void> _loadFont(String family) async {
  final loader = FontLoader(family);
  for (final weight in ['Regular', 'Bold']) {
    final bytes = File('assets/fonts/$family-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

/// What the dialog did: [result] is set once it closed.
class _Run {
  final passwords = <String?>[];
  var deletions = 0;
  bool? result;
}

Future<_Run> _open(
  WidgetTester tester, {
  bool useGoogle = false,
  Future<void> Function()? confirm,
  Future<void> Function()? delete,
  String lang = 'en',
  double scale = 1,
}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  Localization.load(Locale(lang), translations: Translations(_strings(lang)));

  final run = _Run();
  await tester.pumpWidget(MaterialApp(
    locale: Locale(lang),
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(fontFamily: lang == 'ar' ? 'Cairo' : 'Roboto'),
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async {
            run.result = await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (_) => DeleteAccountDialog(
                useGoogle: useGoogle,
                confirmIdentity: (password) async {
                  run.passwords.add(password);
                  await confirm?.call();
                },
                deleteAccount: () async {
                  run.deletions++;
                  await delete?.call();
                },
              ),
            );
          },
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return run;
}

void main() {
  final en = _strings('en');
  Finder text(String key) => find.text(en[key] as String);

  setUpAll(() async {
    await _loadFont('Roboto');
    await _loadFont('Cairo');
  });

  testWidgets('the password is needed, then the account is deleted',
      (tester) async {
    final run = await _open(tester);

    await tester.tap(text('delete_account_confirm'));
    await tester.pumpAndSettle();
    expect(run.passwords, isEmpty, reason: 'empty password');

    await tester.enterText(find.byType(TextField), 'secret');
    await tester.tap(text('delete_account_confirm'));
    await tester.pumpAndSettle();
    expect(run.passwords, ['secret']);
    expect(run.deletions, 1);
    expect(run.result, isTrue);
  });

  for (final (reason, errorKey) in [
    (IdentityFailure.wrongPassword, 'delete_account_wrong_password'),
    (IdentityFailure.wrongAccount, 'delete_account_wrong_user'),
    (IdentityFailure.other, 'delete_account_confirm_failed'),
    (IdentityFailure.cancelled, null),
  ]) {
    testWidgets('T2: identity not confirmed (${reason.name}), nothing deleted',
        (tester) async {
      final run = await _open(
        tester,
        useGoogle: true,
        confirm: () async => throw IdentityException(reason),
      );

      await tester.tap(text('delete_account_google'));
      await tester.pumpAndSettle();
      expect(run.passwords, [null]);
      expect(run.deletions, 0);
      expect(run.result, isNull, reason: 'the dialog stays open');
      for (final key in en.keys.where((k) =>
          k.startsWith('delete_account_wrong') || k.endsWith('_failed'))) {
        expect(text(key), key == errorKey ? findsOneWidget : findsNothing);
      }
    });
  }

  testWidgets('T2: cancelled while Google is open, nothing deleted',
      (tester) async {
    final google = Completer<void>();
    final run =
        await _open(tester, useGoogle: true, confirm: () => google.future);

    await tester.tap(text('delete_account_google'));
    await tester.pump();
    await tester.tap(text('cancel'));
    await tester.pumpAndSettle();
    google.complete();
    await tester.pumpAndSettle();

    expect(run.result, isFalse);
    expect(run.deletions, 0);
  });

  testWidgets('it cannot be closed while deleting; a failure can be retried',
      (tester) async {
    var deleting = Completer<void>();
    final run =
        await _open(tester, useGoogle: true, delete: () => deleting.future);

    await tester.tap(text('delete_account_google'));
    await tester.pump();
    await tester.pump();
    expect(text('delete_account_progress'), findsOneWidget);
    expect(text('cancel'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(DeleteAccountDialog), findsOneWidget);

    deleting.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(text('delete_account_failed'), findsOneWidget);

    deleting = Completer<void>()..complete();
    await tester.tap(text('delete_account_google'));
    await tester.pumpAndSettle();
    expect(run.deletions, 2);
    expect(run.result, isTrue);
  });

  for (final lang in ['en', 'ar']) {
    for (final useGoogle in [true, false]) {
      testWidgets('T10: fits a small screen ($lang, google: $useGoogle)',
          (tester) async {
        await _open(
          tester,
          useGoogle: useGoogle,
          lang: lang,
          scale: 1.6,
          confirm: () async =>
              throw const IdentityException(IdentityFailure.other),
        );
        final button = find.text(_strings(lang)[useGoogle
            ? 'delete_account_google'
            : 'delete_account_confirm'] as String);
        if (!useGoogle) await tester.enterText(find.byType(TextField), 'x');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(button.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
