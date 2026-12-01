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

  test('T2: the adhan service reports playing from the player state events',
      () {
    expect(adhan, contains('ValueNotifier<bool> isPlaying'));
    expect(adhan, contains('onPlayerStateChanged'));
    expect(adhan, contains('state == PlayerState.playing'));
    // Subscribed once, before the first play and from initialize().
    expect(adhan, contains('_stateSubscription ??='));
    final play = adhan.indexOf('Future<void> playAdhan(');
    final listen = adhan.indexOf('_listenToPlayerState();', play);
    final firstPlay = adhan.indexOf('_player.play(', play);
    expect(listen, isNot(-1));
    expect(listen, lessThan(firstPlay));
  });

  test('T3: the scheduler no longer sets the tray flag around playAdhan', () {
    final s = File('lib/core/services/desktop_prayer_scheduler.dart')
        .readAsStringSync();
    expect(s, isNot(contains('setAdhanPlaying')));
    expect(s, isNot(contains('desktop_tray_service.dart')));
    expect(s, contains('DesktopAdhanService.instance.playAdhan('));
  });

  test('T4: the tray follows isPlaying and keeps its stop handler', () {
    final t = File('lib/core/services/desktop_tray_service.dart')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    final init = t.indexOf('Future<void> initialize() async {');
    final initEnd = t.indexOf('String _iconPath()', init);
    final body = t.substring(init, initEnd);
    expect(body, contains('DesktopAdhanService.instance.isPlaying'));
    expect(body, contains('.addListener(_onAdhanPlayingChanged)'));
    // The listener body is guarded (platform channel call inside).
    final handler = t.indexOf('Future<void> _onAdhanPlayingChanged()');
    expect(handler, isNot(-1));
    final handlerBody = t.substring(
        handler, t.indexOf('Future<void> setAdhanPlaying', handler));
    expect(handlerBody, contains('try {'));
    expect(handlerBody, contains('catch (e)'));
    expect(handlerBody, contains('setAdhanPlaying('));
    // Removed again in dispose().
    expect(t, contains('.removeListener(_onAdhanPlayingChanged)'));
    // The stop path is unchanged.
    expect(t, contains('_stopAdhanFromMenu'));
    expect(t, contains("key: 'stop_adhan'"));
  });
}
