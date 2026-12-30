import 'dart:convert';
import 'dart:io';

import 'package:aura_app/core/constants/app_constants.dart';
import 'package:aura_app/core/providers/auth_provider.dart';
import 'package:aura_app/core/services/app_support_service.dart';
import 'package:aura_app/core/widgets/aura_alert.dart';
import 'package:aura_app/features/profile/profile_screen.dart';
import 'package:aura_app/features/profile/support_aura_section.dart';
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Texts are looked up by key: without EasyLocalization `.tr()` returns it.
Future<void> _pump(
  WidgetTester tester,
  Future<void> Function(String text) share,
) =>
    tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SupportAuraSection(service: AppSupportService(share: share)),
      ),
    ));

Future<void> _loadFont(String family) async {
  final loader = FontLoader(family);
  for (final weight in ['Regular', 'Bold']) {
    final bytes = File('assets/fonts/$family-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await _loadFont('Roboto');
    await _loadFont('Cairo');
  });
  tearDown(AuraAlert.clear);

  testWidgets('T5: the share tile shares the message with the link',
      (tester) async {
    final shared = <String>[];
    await _pump(tester, (text) async => shared.add(text));

    await tester.tap(find.text('support_share_title'));
    await tester.pumpAndSettle();

    expect(shared, ['support_share_message\n${AppConstants.playStoreUrl}']);
    expect(find.text('support_error'), findsNothing);
  });

  testWidgets('T6: a failure tells the user', (tester) async {
    await _pump(tester, (_) async => throw Exception('no share sheet'));

    await tester.tap(find.text('support_share_title'));
    await tester.pumpAndSettle();

    expect(find.text('support_error'), findsOneWidget);
  });

  testWidgets('T7: available on Android, not on Windows', (tester) async {
    expect(SupportAuraSection.isAvailable, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the privacy tile opens the policy, and tells about a failure',
      (tester) async {
    final opened = <String>[];
    var works = true;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PrivacyPolicyTile(
          service: AppSupportService(openUrl: (url) async {
            opened.add('$url');
            return works;
          }),
        ),
      ),
    ));

    await tester.tap(find.text('privacy_policy_title'));
    await tester.pumpAndSettle();
    expect(opened, [AppConstants.privacyPolicyUrl]);
    expect(find.text('support_error'), findsNothing);

    works = false;
    await tester.tap(find.text('privacy_policy_title'));
    await tester.pumpAndSettle();
    expect(find.text('support_error'), findsOneWidget);
  });

  testWidgets('T7: not available on Windows', (tester) async {
    expect(SupportAuraSection.isAvailable, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final lang in ['en', 'ar']) {
    for (final scale in [1.0, 1.6]) {
      testWidgets('T8: a guest can reach both tiles ($lang, font x$scale)',
          (tester) async {
        final texts = jsonDecode(
          File('assets/translations/$lang.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        Localization.load(Locale(lang), translations: Translations(texts));
        addTearDown(() => Localization.load(const Locale('en'),
            translations: Translations(const {})));
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: MaterialApp(
            locale: Locale(lang),
            supportedLocales: const [Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: ThemeData(fontFamily: lang == 'ar' ? 'Cairo' : 'Roboto'),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const ProfileScreen(),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text(texts['login'] as String), findsOneWidget);
        for (final key in ['support_share_title', 'support_rate_title']) {
          final tile = find.text(texts[key] as String);
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          expect(tile.hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
