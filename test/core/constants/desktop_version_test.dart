import 'dart:io';

import 'package:aura_app/core/constants/app_constants.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('desktopVersion matches msix_version in pubspec.yaml (F28)', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^\s*msix_version:\s*(\S+)\s*$', multiLine: true)
        .firstMatch(pubspec);

    expect(match, isNotNull, reason: 'msix_version not found in pubspec.yaml');
    expect(AppConstants.desktopVersion, match!.group(1),
        reason:
            'Change AppConstants.desktopVersion together with msix_version');
  });
}
