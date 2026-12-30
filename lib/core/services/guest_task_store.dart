import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/task.dart';

/// One task in the on-device `guest_tasks` list.
///
/// [owner] is null for an unassigned guest task. It is set once the user chose
/// "Sync now" for an account; from then on only that account may see, change
/// or upload the task.
class LocalTaskEntry {
  final Task task;
  final String? owner;

  /// Local changes made after the claim.
  final int revision;

  /// True once a remote write may have been sent.
  final bool attempted;

  /// Deleted by the owner, but a remote copy may exist and must be removed.
  final bool deleted;

  const LocalTaskEntry(
    this.task, {
    this.owner,
    this.revision = 0,
    this.attempted = false,
    this.deleted = false,
  });

  LocalTaskEntry copyWith({
    Task? task,
    String? owner,
    int? revision,
    bool? attempted,
    bool? deleted,
  }) =>
      LocalTaskEntry(
        task ?? this.task,
        owner: owner ?? this.owner,
        revision: revision ?? this.revision,
        attempted: attempted ?? this.attempted,
        deleted: deleted ?? this.deleted,
      );

  factory LocalTaskEntry.fromJson(Map<String, dynamic> json) => LocalTaskEntry(
        Task.fromJson(json),
        owner: json['syncOwner'] as String?,
        revision: json['syncRevision'] as int? ?? 0,
        attempted: json['syncAttempted'] as bool? ?? false,
        deleted: json['syncDeleted'] as bool? ?? false,
      );

  /// An unassigned entry is stored exactly as a plain guest task.
  Map<String, dynamic> toJson() => {
        ...task.toJson(),
        if (owner != null) ...{
          'syncOwner': owner,
          'syncRevision': revision,
          'syncAttempted': attempted,
          'syncDeleted': deleted,
        },
      };
}

/// The only reader and writer of the `guest_tasks` preference.
///
/// Unassigned and claimed tasks share the key, so a claim is one atomic write.
/// All read-modify-write operations are serialized. It fails closed: unreadable
/// data is never overwritten, and after a failed write nothing is read or sent
/// until the last durable value has been written back.
class GuestTaskStore {
  GuestTaskStore();

  static final GuestTaskStore instance = GuestTaskStore();
  static const String key = 'guest_tasks';

  final _changes = StreamController<void>.broadcast();
  final _claims = StreamController<Set<String>>.broadcast(sync: true);
  final _releases = StreamController<String>.broadcast(sync: true);
  final _confirmed = <(String, String)>{};
  Future<void> _tail = Future.value();

  // SharedPreferences changes its cache even when the write fails.
  bool _unsaved = false;
  String? _durable;

  /// Upload runs in progress and reconnect requests, by uid (GuestTaskSync).
  final running = <String, Future<bool>>{};
  final rerun = <String>{};

  /// Fires after every successful write.
  Stream<void> get changes => _changes.stream;

  /// Ids that just left the unassigned guest list (delivered synchronously).
  Stream<Set<String>> get claims => _claims.stream;

  /// Ids whose upload was just confirmed (delivered synchronously).
  Stream<String> get releases => _releases.stream;

  /// True if [uid]'s task [id] was confirmed on the server in this process.
  bool wasConfirmed(String uid, String id) => _confirmed.contains((uid, id));

  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<bool> _put(SharedPreferences prefs, String? value) async {
    try {
      return value == null
          ? await prefs.remove(key)
          : await prefs.setString(key, value);
    } catch (e) {
      debugPrint('GuestTaskStore: Write failed - $e');
      return false;
    }
  }

  Future<List<LocalTaskEntry>> _read() async {
    final prefs = await SharedPreferences.getInstance();
    if (_unsaved) {
      if (!await _put(prefs, _durable)) {
        throw StateError('Local tasks are not durable');
      }
      _unsaved = false;
    }
    final json = prefs.getString(key);
    if (json == null) return [];
    // One bad record fails the whole read, so nothing gets rewritten.
    return (jsonDecode(json) as List)
        .map((e) => LocalTaskEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Call only after [_read] in the same locked action.
  Future<void> _write(List<LocalTaskEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    final before = prefs.getString(key);
    final next = entries.isEmpty
        ? null
        : jsonEncode(entries.map((e) => e.toJson()).toList());
    if (!await _put(prefs, next)) {
      _durable = before;
      _unsaved = !await _put(prefs, before);
      throw StateError('Local tasks were not saved');
    }
    _changes.add(null);
  }

  Future<List<Task>> unassigned() => _locked(() async => [
        for (final e in await _read())
          if (e.owner == null) e.task,
      ]);

  /// Everything still waiting for [uid], including pending deletions.
  Future<List<LocalTaskEntry>> ownedBy(String uid) => _locked(() async => [
        for (final e in await _read())
          if (e.owner == uid) e,
      ]);

  /// Replaces the unassigned tasks. Claimed tasks are never touched, and a
  /// stale copy of a claimed task in [tasks] is ignored. Throws, leaving the
  /// stored data as it was, if it cannot be read or saved.
  Future<void> replaceUnassigned(List<Task> tasks) => _locked(() async {
        final claimed = (await _read()).where((e) => e.owner != null).toList();
        final claimedIds = claimed.map((e) => e.task.id).toSet();
        await _write([
          for (final t in tasks)
            if (!claimedIds.contains(t.id)) LocalTaskEntry(t),
          ...claimed,
        ]);
      });

  /// Assigns the unassigned tasks in [ids] to [uid]. Returns false, changing
  /// nothing, if [stillCurrent] fails or the batch is stale: an id that is
  /// neither unassigned, nor already [uid]'s, nor already uploaded for [uid].
  Future<bool> claim(
          String uid, Set<String> ids, bool Function() stillCurrent) =>
      _locked(() async {
        final entries = await _read();
        if (!stillCurrent()) return false;
        final available = {
          for (final e in entries)
            if (e.owner == null || e.owner == uid) e.task.id,
        };
        if (!ids
            .every((id) => available.contains(id) || wasConfirmed(uid, id))) {
          return false;
        }
        final claimed = <String>{};
        for (var i = 0; i < entries.length; i++) {
          final e = entries[i];
          if (e.owner != null || !ids.contains(e.task.id)) continue;
          entries[i] = e.copyWith(owner: uid);
          claimed.add(e.task.id);
        }
        if (claimed.isNotEmpty) {
          await _write(entries);
          _claims.add(claimed);
        }
        return true;
      });

  /// Rewrites [uid]'s entry [id]; a null result from [change] removes it.
  /// Returns false when [uid] has no such entry.
  Future<bool> _rewrite(String uid, String id,
          LocalTaskEntry? Function(LocalTaskEntry) change) =>
      _locked(() async {
        final entries = await _read();
        final i = entries.indexWhere((e) => e.owner == uid && e.task.id == id);
        if (i == -1) return false;
        final next = change(entries[i]);
        if (identical(next, entries[i])) return true;
        if (next == null) {
          entries.removeAt(i);
        } else {
          entries[i] = next;
        }
        await _write(entries);
        return true;
      });

  /// Records that a remote write is about to be sent. Returns the entry as it
  /// is now, or null if it no longer exists.
  Future<LocalTaskEntry?> markAttempted(String uid, String id) async {
    LocalTaskEntry? marked;
    await _rewrite(
        uid, id, (e) => marked = e.attempted ? e : e.copyWith(attempted: true));
    return marked;
  }

  /// Removes an entry after the server confirmed [sent]. An entry changed in
  /// the meantime stays pending.
  Future<void> confirm(String uid, LocalTaskEntry sent) async {
    final id = sent.task.id;
    var removed = false;
    // Recorded before the write so change listeners already see it.
    _confirmed.add((uid, id));
    try {
      await _rewrite(uid, id, (e) {
        removed = e.revision == sent.revision && e.deleted == sent.deleted;
        return removed ? null : e;
      });
    } catch (_) {
      removed = false;
      rethrow;
    } finally {
      if (!removed) _confirmed.remove((uid, id));
    }
    if (removed) _releases.add(id);
  }

  /// Applies [change] to the latest local copy, so no concurrent edit is lost.
  /// Returns null if [uid] has no live pending task [id].
  Future<Task?> updateOwned(
      String uid, String id, Task Function(Task) change) async {
    Task? updated;
    await _rewrite(uid, id, (e) {
      if (e.deleted) return e;
      updated = change(e.task);
      return e.copyWith(task: updated, revision: e.revision + 1);
    });
    return updated;
  }

  Future<bool> deleteOwned(String uid, String id) => _rewrite(
      uid,
      id,
      (e) => e.attempted
          ? e.copyWith(deleted: true, revision: e.revision + 1)
          : null);

  /// Drops everything [uid] accepted, after the account was deleted.
  /// Unassigned guest tasks stay.
  Future<void> removeOwned(String uid) => _locked(() async {
        final entries = await _read();
        final kept = entries.where((e) => e.owner != uid).toList();
        if (kept.length != entries.length) await _write(kept);
      });
}

/// The account's view of its tasks: [remote] with the not yet uploaded
/// [pending] entries laid over it.
List<Task> mergePendingTasks(
  List<Task> remote,
  List<LocalTaskEntry> pending, {
  bool Function(Task)? matches,
  int? limit,
}) {
  if (pending.isEmpty) return remote;
  final ids = pending.map((e) => e.task.id).toSet();
  final merged = [
    ...remote.where((t) => !ids.contains(t.id)),
    for (final e in pending)
      if (!e.deleted && (matches == null || matches(e.task))) e.task,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return limit == null ? merged : merged.take(limit).toList();
}

/// [mergePendingTasks] as a stream: re-emits when either side changes. Pending
/// tasks are shown even while the remote side has nothing (offline) or fails.
///
/// When an entry is confirmed, it is folded into the last remote result, so it
/// does not vanish until a polling remote (desktop) next answers.
Stream<List<Task>> overlayPendingTasks(
  Stream<List<Task>> remote, {
  required Stream<void> changes,
  required Future<List<LocalTaskEntry>> Function() pending,
  bool Function(String id)? wasConfirmed,
  bool Function(Task)? matches,
  int? limit,
}) {
  late StreamController<List<Task>> controller;
  StreamSubscription<List<Task>>? remoteSub;
  StreamSubscription<void>? changesSub;
  List<Task>? latest;
  var known = <LocalTaskEntry>[];
  var queue = Future<void>.value();

  void emit({Object? error, StackTrace? stack}) {
    queue = queue.then((_) async {
      var entries = known;
      try {
        entries = await pending();
      } catch (e) {
        debugPrint('GuestTaskStore: Error reading pending tasks - $e');
      }
      if (controller.isClosed) return;
      final ids = entries.map((e) => e.task.id).toSet();
      for (final gone in known) {
        final id = gone.task.id;
        if (ids.contains(id) || !(wasConfirmed?.call(id) ?? false)) continue;
        final rest = [...?latest?.where((t) => t.id != id)];
        if (!gone.deleted && (matches == null || matches(gone.task))) {
          rest.add(gone.task);
          rest.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        }
        latest = rest;
      }
      known = entries;
      if (error != null && entries.isEmpty) {
        controller.addError(error, stack);
      } else if (latest != null || entries.isNotEmpty) {
        controller.add(mergePendingTasks(latest ?? [], entries,
            matches: matches, limit: limit));
      }
    });
  }

  controller = StreamController<List<Task>>(
    onListen: () {
      changesSub = changes.listen((_) => emit());
      remoteSub = remote.listen(
        (tasks) {
          latest = tasks;
          emit();
        },
        onError: (Object e, StackTrace s) => emit(error: e, stack: s),
      );
      emit();
    },
    onCancel: () async {
      await changesSub?.cancel();
      await remoteSub?.cancel();
    },
  );
  return controller.stream;
}
