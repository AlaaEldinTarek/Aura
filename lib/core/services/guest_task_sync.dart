import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/task.dart';
import 'guest_task_store.dart';

/// What the server is known to hold for a task.
enum RemoteCopy {
  absent,
  confirmed,

  /// The answer reflects this device's own cache or unacknowledged writes,
  /// which the server may still reject.
  unconfirmed,
}

RemoteCopy remoteCopyOf({
  required bool exists,
  required bool isFromCache,
  required bool hasPendingWrites,
}) {
  if (isFromCache || hasPendingWrites) return RemoteCopy.unconfirmed;
  return exists ? RemoteCopy.confirmed : RemoteCopy.absent;
}

/// Remote side of the guest-task upload. [write] and [delete] complete only
/// after the server acknowledged them, and throw otherwise.
abstract class GuestTaskRemote {
  Future<RemoteCopy> lookUp(String uid, String id);
  Future<void> write(String uid, Task task);
  Future<void> delete(String uid, String id);
}

/// `users/{uid}/tasks/{id}`, where id is the local task id: repeating a write
/// can never create a second document.
class FirestoreGuestTaskRemote implements GuestTaskRemote {
  static const _timeout = Duration(seconds: 10);

  DocumentReference<Map<String, dynamic>> _doc(String uid, String id) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('tasks')
          .doc(id);

  @override
  Future<RemoteCopy> lookUp(String uid, String id) async {
    final doc = await _doc(uid, id)
        .get(const GetOptions(source: Source.server))
        .timeout(_timeout);
    return remoteCopyOf(
      exists: doc.exists,
      isFromCache: doc.metadata.isFromCache,
      hasPendingWrites: doc.metadata.hasPendingWrites,
    );
  }

  @override
  Future<void> write(String uid, Task task) =>
      _doc(uid, task.id).set(task.toFirestore()).timeout(_timeout);

  @override
  Future<void> delete(String uid, String id) =>
      _doc(uid, id).delete().timeout(_timeout);
}

/// Claims guest tasks for an account and uploads them.
class GuestTaskSync {
  GuestTaskSync({
    required this.store,
    required this.remote,
    required this.currentUid,
  });

  /// uid owed one sync prompt since its last actual sign-in.
  static const promptKey = 'guest_sync_prompt_uid';

  /// Offer flag written by earlier versions. It is not consent to upload.
  static const legacyPendingKey = 'pending_guest_migration_uid';

  final GuestTaskStore store;
  final GuestTaskRemote remote;
  final String? Function() currentUid;

  /// Call on every actual sign-in (not on session restore). Never throws: a
  /// failed prompt flag must not disturb the rest of sign-in.
  static Future<void> noteSignIn(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(promptKey, uid);
    } catch (e) {
      debugPrint('GuestTaskSync: Sync prompt not recorded - $e');
    }
  }

  /// Returns true once per sign-in of [uid].
  Future<bool> consumePrompt(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    // Read and remove without an await in between: only one caller wins.
    final noted = prefs.getString(promptKey) == uid;
    final owed = noted || prefs.getString(legacyPendingKey) == uid;
    final removals = [
      prefs.remove(legacyPendingKey),
      if (noted) prefs.remove(promptKey),
    ];
    try {
      await Future.wait(removals);
    } catch (e) {
      debugPrint('GuestTaskSync: Sync prompt flag not removed - $e');
    }
    return owed;
  }

  /// The user chose "Sync now" for [uid] and the tasks in [ids]. True only when
  /// everything [uid] owns is confirmed on the server, false when it stays
  /// pending, null when the offer is stale or the account changed.
  Future<bool?> accept(String uid, Set<String> ids) async {
    if (!await store.claim(uid, ids, () => currentUid() == uid)) return null;
    // A run started before this claim may not include it.
    await store.running[uid];
    return sync(uid);
  }

  /// Uploads what [uid] already owns. Concurrent calls share one run; a call
  /// with [reconnected] makes a failing run try once more.
  Future<bool> sync(String uid, {bool reconnected = false}) {
    final active = store.running[uid];
    if (active != null) {
      if (reconnected) store.rerun.add(uid);
      return active;
    }
    return store.running[uid] = _run(uid).whenComplete(() {
      store.running.remove(uid);
    });
  }

  Future<bool> _run(String uid) async {
    store.rerun.remove(uid);
    var done = await _upload(uid);
    // Each extra pass consumes one reconnect event, so this cannot spin.
    while (store.rerun.remove(uid) && !done && currentUid() == uid) {
      done = await _upload(uid);
    }
    return done;
  }

  static bool _isOffline(Object e) =>
      e is TimeoutException ||
      (e is FirebaseException &&
          (e.code == 'unavailable' || e.code == 'deadline-exceeded'));

  Future<bool> _upload(String uid) async {
    try {
      var failed = false;
      // Further passes pick up tasks changed while they were being sent.
      for (var pass = 0; pass < 3 && !failed; pass++) {
        final pending = await store.ownedBy(uid);
        if (pending.isEmpty) break;
        for (final entry in pending) {
          if (currentUid() != uid) return false;
          try {
            await _send(uid, entry.task.id);
          } catch (e) {
            debugPrint('GuestTaskSync: Upload failed, kept on device - $e');
            failed = true;
            // The rest would only time out one by one.
            if (_isOffline(e)) break;
          }
        }
      }
      return currentUid() == uid && (await store.ownedBy(uid)).isEmpty;
    } catch (e) {
      debugPrint('GuestTaskSync: Sync failed - $e');
      return false;
    }
  }

  Future<void> _send(String uid, String id) async {
    final entry = await store.markAttempted(uid, id);
    if (entry == null || currentUid() != uid) return;
    if (entry.deleted) {
      await remote.delete(uid, id);
    } else {
      final copy = await remote.lookUp(uid, id);
      if (currentUid() != uid) return;
      // A confirmed document is an earlier commit of this task; leave it unless
      // the local copy changed since the claim. A write of a changed copy is
      // itself acknowledged by the server.
      if (entry.revision > 0 || copy == RemoteCopy.absent) {
        await remote.write(uid, entry.task);
      } else if (copy == RemoteCopy.unconfirmed) {
        throw StateError('Earlier write not yet acknowledged');
      }
    }
    await store.confirm(uid, entry);
  }
}
