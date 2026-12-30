import '../models/prayer_record.dart';

/// Reads the records from [from] on, and before [before] when it is given.
/// `fromCache` is true when the server did not answer (offline): the list may
/// then be incomplete.
typedef PrayerRecordLoader
    = Future<({List<PrayerRecord> records, bool fromCache})> Function(
        String uid, DateTime from, DateTime? before);

/// One account's prayer records in memory, so the achievement checks and the
/// Profile numbers do not read the same documents again
/// (docs/designs/fix-f47g.md).
///
/// It holds every record from the oldest day asked for until now. An offline
/// or failed read is never kept, so it cannot pass for "no prayers".
class PrayerRecordStore {
  PrayerRecordStore(this._load, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  /// After this, changes made on another phone are picked up.
  static const maxAge = Duration(hours: 6);

  final PrayerRecordLoader _load;
  final DateTime Function() _now;

  String? _uid;
  DateTime? _from;
  DateTime? _loadedAt;
  List<PrayerRecord> _records = [];

  /// Changes made while a read is running: its result may not include them.
  final List<void Function()> _duringLoad = [];
  bool _loading = false;
  int _generation = 0;
  Future<void> _tail = Future.value();

  /// [uid]'s records from the day [from] on, by date and then by id (the order
  /// Firestore returns). Reads only what is not in memory yet.
  Future<List<PrayerRecord>> since(String uid, DateTime from) {
    if (uid != _uid) {
      clear();
      _uid = uid;
    }
    // One read at a time, so checks that start together share it.
    final result = _tail.then((_) => _since(uid, from));
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<List<PrayerRecord>> _since(String uid, DateTime from) async {
    final generation = _generation;
    if (uid != _uid) return (await _load(uid, from, null)).records;

    final age = _loadedAt == null ? null : _now().difference(_loadedAt!);
    final expired = age == null || age.isNegative || age >= maxAge;
    if (!expired && !from.isBefore(_from!)) return _slice(from);

    _loading = true;
    _duringLoad.clear();
    try {
      final loaded = await _load(uid, from, expired ? null : _from);
      if (generation != _generation) return loaded.records;
      final records = [...loaded.records, if (!expired) ..._records];
      if (loaded.fromCache) return records;

      _records = records;
      _from = from;
      if (expired) _loadedAt = _now();
      for (final change in _duringLoad) {
        change();
      }
      return _slice(from);
    } finally {
      _loading = false;
      _duringLoad.clear();
    }
  }

  List<PrayerRecord> _slice(DateTime from) => [
        for (final r in _records)
          if (!r.date.isBefore(from)) r
      ];

  /// Adds a saved record, or replaces the one with the same id.
  void put(String uid, PrayerRecord record) => _change(uid, () {
        _records.removeWhere((r) => r.id == record.id);
        if (_covers(record.date)) _records.add(record);
      });

  /// Removes every record of [prayerName] on [day], old duplicates included.
  void remove(String uid, String prayerName, DateTime day) => _change(
      uid,
      () => _records
          .removeWhere((r) => r.prayerName == prayerName && r.date == day));

  /// Takes over a fresh server result for the days from [from] until [to].
  void replaceRange(
          String uid, DateTime from, DateTime to, List<PrayerRecord> records) =>
      _change(uid, () {
        _records
            .removeWhere((r) => !r.date.isBefore(from) && r.date.isBefore(to));
        _records.addAll(records.where((r) => _covers(r.date)));
      });

  bool _covers(DateTime day) => _from != null && !day.isBefore(_from!);

  void _change(String uid, void Function() change) {
    if (uid != _uid) return;
    void apply() {
      change();
      _records.sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });
    }

    apply();
    if (_loading) _duringLoad.add(apply);
  }

  /// Forgets everything (sign-out, account deletion, another account).
  void clear() {
    _generation++;
    _uid = null;
    _from = null;
    _loadedAt = null;
    _records = [];
    _duringLoad.clear();
  }
}
