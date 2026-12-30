import 'dart:async';

import 'package:aura_app/core/models/prayer_record.dart';
import 'package:aura_app/core/services/prayer_record_store.dart';
import 'package:flutter_test/flutter_test.dart';

PrayerRecord _record(DateTime date, String prayer,
        {String uid = 'u1', PrayerStatus status = PrayerStatus.onTime}) =>
    PrayerRecord(
      id: '${prayer}_${date.month}-${date.day}',
      userId: uid,
      prayerName: prayer,
      date: date,
      prayedAt: date,
      status: status,
    );

void main() {
  final day1 = DateTime(2026, 12, 1);
  final day10 = DateTime(2026, 12, 10);
  final day20 = DateTime(2026, 12, 20);

  late DateTime now;
  late Map<String, List<PrayerRecord>> server;
  late List<(String, DateTime, DateTime?)> reads;
  late bool offline;
  late Object? error;
  Completer<void>? gate;
  late PrayerRecordStore store;

  setUp(() {
    now = DateTime(2026, 12, 20, 12);
    server = {
      'u1': [_record(day1, 'Fajr'), _record(day10, 'Fajr')],
      'u2': [_record(day10, 'Isha', uid: 'u2')],
    };
    reads = [];
    offline = false;
    error = null;
    gate = null;
    store = PrayerRecordStore((uid, from, before) async {
      reads.add((uid, from, before));
      if (error != null) throw error!;
      final found = [
        for (final r in server[uid]!)
          if (!r.date.isBefore(from) &&
              (before == null || r.date.isBefore(before)))
            r,
      ];
      await gate?.future;
      return (
        records: offline ? <PrayerRecord>[] : found,
        fromCache: offline,
      );
    }, now: () => now);
  });

  List<String> ids(List<PrayerRecord> records) =>
      [for (final r in records) r.id];

  test('T3: checks that start together read once; older days are added',
      () async {
    final results = await Future.wait([
      store.since('u1', day10),
      store.since('u1', day10),
      store.since('u1', day20),
    ]);
    expect(ids(results[0]), ['Fajr_12-10']);
    expect(ids(results[2]), isEmpty);
    expect(reads, [('u1', day10, null)]);

    expect(ids(await store.since('u1', day1)), ['Fajr_12-1', 'Fajr_12-10']);
    expect(reads.last, ('u1', day1, day10), reason: 'only the missing days');
    await store.since('u1', day10);
    expect(reads, hasLength(2));
  });

  test('T4: recording and unmarking need no new read', () async {
    await store.since('u1', day10);

    store.put('u1', _record(day20, 'Asr'));
    store.put('u1', _record(day20, 'Asr', status: PrayerStatus.late));
    store.put('u1', _record(day1, 'Isha')); // older than the list
    var records = await store.since('u1', day10);
    expect(ids(records), ['Fajr_12-10', 'Asr_12-20']);
    expect(records.last.status, PrayerStatus.late);

    store.remove('u1', 'Fajr_12-10');
    records = await store.since('u1', day10);
    expect(ids(records), ['Asr_12-20']);
    expect(reads, hasLength(1));
  });

  test('marking again before the last old duplicate is deleted is kept',
      () async {
    server['u1']!.add(_record(day10, 'Fajr').copyWith(id: 'old-duplicate'));
    await store.since('u1', day10);

    store.remove('u1', 'Fajr_12-10');
    store.put('u1', _record(day10, 'Fajr', status: PrayerStatus.late));
    store.remove('u1', 'old-duplicate');

    final records = await store.since('u1', day10);
    expect(ids(records), ['Fajr_12-10']);
    expect(records.single.status, PrayerStatus.late);
  });

  test('a prayer recorded while the list loads is not lost', () async {
    gate = Completer<void>();
    final loading = store.since('u1', day10);
    await Future<void>.delayed(Duration.zero);
    store.put('u1', _record(day20, 'Asr'));
    store.remove('u1', 'Fajr_12-10');
    gate!.complete();

    expect(ids(await loading), ['Asr_12-20']);
    expect(ids(await store.since('u1', day10)), ['Asr_12-20']);
  });

  test('a fresh result for one day replaces only that day', () async {
    await store.since('u1', day1);
    store.replaceRange(
        'u1', day10, DateTime(2026, 12, 11), [_record(day10, 'Isha')]);
    expect(ids(await store.since('u1', day1)), ['Fajr_12-1', 'Isha_12-10']);
  });

  test('T7: another account never sees the first one', () async {
    await store.since('u1', day1);
    expect(ids(await store.since('u2', day1)), ['Isha_12-10']);
    store.put('u1', _record(day20, 'Asr'));
    expect(ids(await store.since('u2', day1)), ['Isha_12-10']);

    store.clear();
    await store.since('u2', day1);
    expect(reads, hasLength(3), reason: 'read again after sign-out');
  });

  test('T7: signing out while the list loads keeps nothing', () async {
    gate = Completer<void>();
    final loading = store.since('u1', day1);
    await Future<void>.delayed(Duration.zero);
    store.clear();
    gate!.complete();
    await loading;

    gate = null;
    await store.since('u1', day1);
    expect(reads, hasLength(2));
  });

  test('T9: an offline or failed read is not kept', () async {
    offline = true;
    expect(await store.since('u1', day1), isEmpty);
    offline = false;
    error = Exception('unavailable');
    await expectLater(store.since('u1', day1), throwsException);
    error = null;
    expect(await store.since('u1', day1), hasLength(2));
  });

  test('the list is read again after 6 hours', () async {
    await store.since('u1', day1);
    server['u1']!.add(_record(day20, 'Zuhr'));
    now = now.add(const Duration(hours: 5, minutes: 59));
    expect(await store.since('u1', day1), hasLength(2));
    now = now.add(const Duration(minutes: 1));
    expect(await store.since('u1', day1), hasLength(3));
    expect(reads, hasLength(2));
  });
}
