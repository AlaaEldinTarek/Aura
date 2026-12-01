// Source-text tests for fix/adhan-stop (docs/designs/fix-adhan-stop.md)
//
// T1: DesktopAdhanService.stop() does not seek after stopping. On Windows the
//     stopped player has released its source, the "seeked" event never comes
//     and audioplayers throws a TimeoutException after 30 s.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String adhan;
  setUpAll(() {
    adhan = File('lib/core/services/desktop_adhan_service.dart')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
  });

  test('T1: stop() stops the player and does not seek', () {
    final start = adhan.indexOf('Future<void> stop() async {');
    expect(start, isNot(-1), reason: 'stop() not found');
    final end = adhan.indexOf('void setEnabled', start);
    expect(end, greaterThan(start));
    final body = adhan.substring(start, end);

    expect(body, contains('await _player.stop();'));
    expect(body, isNot(contains('seek(')),
        reason: 'seek after stop never completes on Windows (30 s timeout)');
    expect(body, contains('catch (e)'), reason: 'stop() must stay guarded');
  });
}
