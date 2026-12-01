import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Source-text test for the exact-alarm sites left out of F51r
/// (docs/designs/fix-f51r.md, Decision 1; docs/designs/fix-f51r-extra.md).
/// There were five; ToggleSilentModeReceiver.scheduleSilentOff was removed with
/// dead code (F51q), so four remain.
/// On Android 12-12L, AlarmManager.setExact* can throw SecurityException when
/// "Alarms & reminders" is revoked. Each site must wrap its exact-alarm call in
/// try/catch (e: SecurityException) and return before the "scheduled" log line
/// (the MainActivity test alarm answers the channel with an error instead).
void main() {
  const dir = 'android/app/src/main/kotlin/com/aura/hala';

  String source(String file) =>
      File('$dir/$file').readAsStringSync().replaceAll('\r\n', '\n');

  /// The text of the function that starts at the first match of [signature],
  /// up to the next member-level `fun` (or the end of the file).
  String functionBody(String file, String signature) {
    final s = source(file);
    final start = s.indexOf(signature);
    expect(start, isNot(-1), reason: '$file: $signature not found');
    final rest = s.substring(start + signature.length);
    final next = RegExp(r'\n {4,8}(private |internal )?fun ').firstMatch(rest);
    return s.substring(
        start, next == null ? s.length : start + signature.length + next.start);
  }

  void expectGuarded(String file, String signature, {required String logMark}) {
    final b = functionBody(file, signature);
    final call = b.indexOf('alarmManager.setExactAndAllowWhileIdle(');
    final legacy = b.indexOf('alarmManager.setExact(');
    expect(call, isNot(-1), reason: '$signature: exact call missing');
    final tryIdx = b.lastIndexOf('try {', call);
    expect(tryIdx, isNot(-1), reason: '$signature: no try before the call');
    final catchIdx = b.indexOf('catch (e: SecurityException)', legacy);
    expect(catchIdx, isNot(-1),
        reason: '$signature: no catch (e: SecurityException) after the call');
    expect(catchIdx, greaterThan(legacy),
        reason: '$signature: catch must follow the legacy setExact branch');
    final retIdx = b.indexOf('return', catchIdx);
    final logIdx = b.indexOf(logMark, catchIdx);
    expect(logIdx, isNot(-1),
        reason: '$signature: log line "$logMark" missing');
    expect(retIdx, isNot(-1), reason: '$signature: catch must return');
    expect(retIdx, lessThan(logIdx),
        reason: '$signature: return must come before the "scheduled" log');
  }

  test('T1: AzkarAlarmReceiver.schedule guards setExact', () {
    expectGuarded('AzkarAlarmReceiver.kt', 'fun schedule(',
        logMark: '[AZKAR] Scheduled');
  });

  test('T2: DailySummaryReceiver.schedule guards setExact', () {
    expectGuarded('DailySummaryReceiver.kt', 'fun schedule(',
        logMark: 'Daily summary scheduled');
  });

  test('T3: FocusModeReceiver.scheduleFocusAlarm guards setExact', () {
    expectGuarded('FocusModeReceiver.kt', 'fun scheduleFocusAlarm(',
        logMark: '[FOCUS] Scheduled alarm');
  });

  test('T5: the MainActivity test adhan alarm answers the channel once', () {
    final s = source('MainActivity.kt');
    final start = s.indexOf('"testAdhanNow" ->');
    expect(start, isNot(-1));
    final end = s.indexOf('"rearmReminderAlarms" ->', start);
    final b = s.substring(start, end);
    final tryIdx = b.indexOf('try {');
    final call = b.indexOf('alarmManager.setExactAndAllowWhileIdle(');
    final success = b.indexOf('result.success(true)');
    final catchIdx = b.indexOf('catch (e: SecurityException)');
    expect(tryIdx, isNot(-1));
    expect(tryIdx, lessThan(call), reason: 'try must precede the exact call');
    expect(success, greaterThan(call));
    expect(success, lessThan(catchIdx),
        reason: 'success is sent inside the try, only when scheduling worked');
    expect(b.substring(catchIdx), contains('result.error("EXACT_ALARM_DENIED"'),
        reason: 'a revoked permission answers the channel with an error');
    expect('result.success(true)'.allMatches(b).length, 1,
        reason: 'the handler must answer exactly once');
  });

  test('T6: each of the three files still has exactly one exact-alarm site',
      () {
    // A new exact-alarm call in these files would need its own guard and test.
    // (Azkar has other, unrelated SecurityException catches, so the catch
    // count is not asserted here.) ToggleSilentModeReceiver.scheduleSilentOff
    // was the fourth site; it went with the dead ENABLE_SILENT branch (F51q,
    // docs/designs/fix-f51q-rest.md), so that file is no longer listed.
    for (final f in [
      'AzkarAlarmReceiver.kt',
      'DailySummaryReceiver.kt',
      'FocusModeReceiver.kt',
    ]) {
      final calls = 'alarmManager.setExactAndAllowWhileIdle('
          .allMatches(source(f))
          .length;
      expect(calls, 1, reason: '$f: exactly one exact-alarm site expected');
    }
  });
}
