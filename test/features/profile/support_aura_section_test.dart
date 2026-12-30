import 'package:aura_app/core/constants/app_constants.dart';
import 'package:aura_app/core/services/app_support_service.dart';
import 'package:aura_app/core/widgets/aura_alert.dart';
import 'package:aura_app/features/profile/support_aura_section.dart';
import 'package:flutter/material.dart';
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

void main() {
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

  testWidgets('T7: not available on Windows', (tester) async {
    expect(SupportAuraSection.isAvailable, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
