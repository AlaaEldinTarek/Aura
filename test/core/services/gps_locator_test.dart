import 'dart:async';

import 'package:aura_app/core/services/gps_locator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

/// F77: Google's "Location Accuracy" prompt must not come back after a refusal
/// (docs/designs/fix-f77-location-prompt-loop.md).
final _now = DateTime(2026, 12, 23, 12);

Position _pos(double latitude, {Duration age = Duration.zero}) => Position(
      latitude: latitude,
      longitude: 31,
      timestamp: _now.subtract(age),
      accuracy: 0,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

class _Calls {
  int google = 0;
  int system = 0;
  int lastKnown = 0;
}

void main() {
  late _Calls calls;

  setUp(() => calls = _Calls());

  GpsLocator locator({
    Future<Position> Function()? google,
    Future<Position> Function()? system,
    Future<Position?> Function()? lastKnown,
  }) =>
      GpsLocator(
        googlePosition: () {
          calls.google++;
          return google?.call() ??
              Future.error(const LocationServiceDisabledException());
        },
        systemPosition: () {
          calls.system++;
          return system?.call() ?? Future.value(_pos(2));
        },
        lastKnownPosition: () {
          calls.lastKnown++;
          return lastKnown?.call() ?? Future.value(null);
        },
        now: () => _now,
      );

  test('T1: with the setting on, only the Google call is used', () async {
    final l = locator(google: () async => _pos(1));
    expect((await l.locate()).latitude, 1);
    expect((await l.locate()).latitude, 1);
    expect(calls.google, 2);
    expect(calls.system + calls.lastKnown, 0);
  });

  test('T2: after a refusal the Google call is never used again', () async {
    final l = locator();
    for (var i = 0; i < 5; i++) {
      expect((await l.locate()).latitude, 2);
    }
    expect(calls.google, 1);
    expect(calls.system, 5);
  });

  test('T3: two calls at the same time share one Google call', () async {
    final prompt = Completer<Position>();
    final l = locator(google: () => prompt.future);
    final first = l.locate();
    final second = l.locate();
    prompt.complete(_pos(1));
    expect((await first).latitude, 1);
    expect((await second).latitude, 1);
    expect(calls.google, 1);
  });

  test('T4: a resume before or after the refusal opens no second prompt',
      () async {
    final prompt = Completer<Position>();
    final l = locator(google: () => prompt.future);
    final first = l.locate();
    final resumeBefore = l.locate();
    prompt.completeError(const LocationServiceDisabledException());
    expect((await first).latitude, 2);
    expect((await resumeBefore).latitude, 2);
    final resumeAfter = await l.locate();
    expect(resumeAfter.latitude, 2);
    expect(calls.google, 1);
  });

  test('T5: a last known position of 15 minutes is used without waiting',
      () async {
    final l = locator(
        lastKnown: () async => _pos(3, age: const Duration(minutes: 15)));
    expect((await l.locate()).latitude, 3);
    expect(calls.system, 0);
  });

  group('T6: last known position older than 15 minutes', () {
    Future<Position?> old() async => _pos(3, age: const Duration(minutes: 16));

    test('a new position wins', () async {
      expect((await locator(lastKnown: old).locate()).latitude, 2);
    });

    test('the old one is used when the new one times out', () async {
      final l = locator(
          lastKnown: old,
          system: () => Future.error(TimeoutException('no fix')));
      expect((await l.locate()).latitude, 3);
    });
  });

  test('T7: no position at all is an error, and the next call tries again',
      () async {
    final l = locator(system: () => Future.error(TimeoutException('no fix')));
    await expectLater(l.locate(), throwsA(isA<TimeoutException>()));
    await expectLater(l.locate(), throwsA(isA<TimeoutException>()));
    expect(calls.google, 1);
    expect(calls.system, 2);
  });

  test('T7b: a failing last known lookup does not stop the new position',
      () async {
    final l = locator(lastKnown: () => Future.error(Exception('plugin')));
    expect((await l.locate()).latitude, 2);
  });

  test('T8: another error is not a refusal', () async {
    var fail = true;
    final l = locator(
        google: () async =>
            fail ? throw const PermissionDeniedException('denied') : _pos(1));
    await expectLater(l.locate(), throwsA(isA<PermissionDeniedException>()));
    fail = false;
    expect((await l.locate()).latitude, 1);
    expect(calls.google, 2);
    expect(calls.system + calls.lastKnown, 0);
  });
}
