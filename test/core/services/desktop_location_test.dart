// Tests for fix/windows-location (docs/designs/fix-windows-location.md)
//
// T1-T5: chooseDesktopLocation picks manual > fresh cache > detected > stale
//        cache > Mecca.
// T6:    getBestLocation's desktop branch runs the chain in that order and the
//        background refresh has a caller.
// T7:    the dialog's Auto-detect no longer goes through getBestLocation
//        (which returned Mecca as if it were detected).
// T8:    the retry gap for the IP lookup.

import 'dart:io';

import 'package:aura_app/core/services/location_service.dart';
import 'package:flutter_test/flutter_test.dart';

LocationData _loc(String city) =>
    LocationData(latitude: 1, longitude: 2, cityName: city);

void main() {
  group('chooseDesktopLocation', () {
    test('T1: manual wins over everything', () {
      final r = chooseDesktopLocation(
        manual: _loc('manual'),
        fresh: _loc('fresh'),
        detected: _loc('detected'),
        stale: _loc('stale'),
      );
      expect(r.cityName, 'manual');
    });

    test('T2: fresh cache wins over a detected location', () {
      final r = chooseDesktopLocation(
        fresh: _loc('fresh'),
        detected: _loc('detected'),
        stale: _loc('stale'),
      );
      expect(r.cityName, 'fresh');
    });

    test('T3: detected wins over a stale cache', () {
      final r = chooseDesktopLocation(
        detected: _loc('detected'),
        stale: _loc('stale'),
      );
      expect(r.cityName, 'detected');
    });

    test('T4: stale cache wins over Mecca', () {
      final r = chooseDesktopLocation(stale: _loc('stale'));
      expect(r.cityName, 'stale');
    });

    test('T5: nothing at all gives Mecca', () {
      final r = chooseDesktopLocation();
      expect(r.cityName, 'Mecca');
      expect(r.latitude, 21.4225);
      expect(r.longitude, 39.8262);
    });
  });

  group('source', () {
    late String svc;
    setUpAll(() {
      svc = File('lib/core/services/location_service.dart')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
    });

    test('T6: desktop branch order and the background refresh caller', () {
      final start =
          svc.indexOf('Future<LocationData> getBestLocation() async {');
      expect(start, isNot(-1));
      final end = svc.indexOf('// Fall back to GPS', start);
      expect(end, greaterThan(start));
      final body = svc.substring(start, end);

      final manual = body.indexOf('getManualLocation()');
      final fresh = body.indexOf('_getCachedDesktopLocation()');
      final stale = body.indexOf('_getCachedDesktopLocation(maxAge: null)');
      final detect = body.indexOf('detectDesktopLocation()');
      final choose = body.indexOf('chooseDesktopLocation(');
      expect(
          [manual, fresh, stale, detect, choose].every((i) => i >= 0), isTrue,
          reason: 'one step of the chain is missing');
      expect(manual, lessThan(fresh));
      expect(fresh, lessThan(stale));
      expect(stale, lessThan(detect));
      expect(detect, lessThan(choose));
      expect(body, contains('_updateIpLocationInBackground();'),
          reason: 'a stale cache must trigger the background refresh');
      expect(body, contains('if (_isDesktop)'),
          reason: 'the chain must stay desktop-only');
    });

    test('T7: Auto-detect uses detectDesktopLocation, not getBestLocation', () {
      final dlg = File('lib/core/widgets/desktop_location_dialog.dart')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      final start = dlg.indexOf('Future<void> _autoDetect() async {');
      expect(start, isNot(-1));
      final end = dlg.indexOf('void _selectCity', start);
      final body = dlg.substring(start, end);
      expect(body, contains('detectDesktopLocation()'));
      expect(body, isNot(contains('getBestLocation')));
      expect(body, isNot(contains('clearManualLocation')));
      expect(body, contains("'location_detect_failed'.tr()"));
    });
  });

  group('ipLookupAllowed', () {
    test('T8: no earlier attempt, or one older than the gap, is allowed', () {
      final now = DateTime(2026, 12, 1, 12, 0);
      expect(ipLookupAllowed(null, now), isTrue);
      expect(ipLookupAllowed(now.subtract(const Duration(minutes: 10)), now),
          isTrue);
      expect(ipLookupAllowed(now.subtract(const Duration(minutes: 9)), now),
          isFalse);
      expect(ipLookupAllowed(now, now), isFalse);
    });
  });
}
