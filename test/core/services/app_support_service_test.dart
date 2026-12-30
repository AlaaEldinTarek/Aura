import 'dart:convert';
import 'dart:io';

import 'package:aura_app/core/services/app_support_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_review/in_app_review.dart';

class _FakeReview implements InAppReview {
  _FakeReview({this.fails = false});

  final bool fails;
  final calls = <String>[];

  @override
  Future<bool> isAvailable() async {
    calls.add('isAvailable');
    return true;
  }

  @override
  Future<void> requestReview() async => calls.add('requestReview');

  @override
  Future<void> openStoreListing({
    String? appStoreId,
    String? microsoftStoreId,
  }) async {
    calls.add('openStoreListing');
    if (fails) throw PlatformException(code: 'error');
  }
}

void main() {
  test('T1: shares the message, a new line, then the Play link', () async {
    final shared = <String>[];
    final service = AppSupportService(
      share: (text) async => shared.add(text),
      review: _FakeReview(),
    );

    expect(await service.shareApp('Hello'), isTrue);
    expect(shared, [
      'Hello\nhttps://play.google.com/store/apps/details?id=com.aura.hala',
    ]);
  });

  test('T2: rate opens the store page and never asks for a review', () async {
    final review = _FakeReview();
    final service = AppSupportService(share: (_) async {}, review: review);

    expect(await service.openStorePage(), isTrue);
    expect(review.calls, ['openStoreListing']);
  });

  group('T3: a plugin error returns false and does not throw', () {
    test('share', () async {
      final service = AppSupportService(
        share: (_) async => throw PlatformException(code: 'error'),
        review: _FakeReview(),
      );
      expect(await service.shareApp('Hello'), isFalse);
    });

    test('rate', () async {
      final service = AppSupportService(
        share: (_) async {},
        review: _FakeReview(fails: true),
      );
      expect(await service.openStorePage(), isFalse);
    });
  });

  for (final language in ['en', 'ar']) {
    test('the privacy policy and deletion texts exist in $language.json', () {
      final texts = jsonDecode(
        File('assets/translations/$language.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      for (final key in [
        'privacy_policy_title',
        for (final part in [
          'title',
          'subtitle',
          'body',
          'password',
          'confirm',
          'google',
          'progress',
          'done',
          'failed',
          'confirm_failed',
          'wrong_password',
          'wrong_user',
        ])
          'delete_account_$part',
      ]) {
        expect(texts[key], isA<String>(), reason: key);
      }
    });

    test('T4: every text exists in $language.json', () {
      final texts = jsonDecode(
        File('assets/translations/$language.json').readAsStringSync(),
      ) as Map<String, dynamic>;

      for (final key in [
        'support_section_title',
        'support_share_title',
        'support_share_subtitle',
        'support_rate_title',
        'support_rate_subtitle',
        'support_share_message',
        'support_error',
      ]) {
        expect(texts[key], isA<String>(), reason: key);
        expect((texts[key] as String).trim(), isNotEmpty, reason: key);
      }
    });
  }
}
