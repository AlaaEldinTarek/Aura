import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/guest_task_store.dart';
import '../services/guest_task_sync.dart';
import 'connectivity_provider.dart';

/// The signed-in account, with a label that identifies it.
typedef GuestSyncAccount = ({String uid, String label});

/// The batch shown to the user; "Sync now" applies to exactly this.
typedef GuestSyncOffer = ({
  GuestSyncAccount account,
  Set<String> taskIds,
});

/// Email, else phone, else uid. A display name is not unique.
String guestSyncAccountLabel(
        {required String uid, String? email, String? phone}) =>
    [email, phone]
        .firstWhere((v) => v != null && v.isNotEmpty, orElse: () => uid)!;

class GuestMigrationState {
  /// Null when signed out: guests are never offered a sync.
  final GuestSyncAccount? account;

  /// Unassigned guest tasks on this device.
  final Set<String> unassignedIds;

  /// Changes already claimed by [account] that are not on the server yet.
  final int pendingCount;

  const GuestMigrationState({
    this.account,
    this.unassignedIds = const {},
    this.pendingCount = 0,
  });

  bool get isPending =>
      account != null && (unassignedIds.isNotEmpty || pendingCount > 0);

  GuestSyncOffer? get offer =>
      isPending ? (account: account!, taskIds: Set.of(unassignedIds)) : null;
}

class GuestMigrationNotifier extends StateNotifier<GuestMigrationState> {
  final GuestTaskSync _sync;
  final GuestSyncAccount? Function() _account;
  StreamSubscription<void>? _changes;

  GuestMigrationNotifier({
    required GuestTaskSync sync,
    required GuestSyncAccount? Function() account,
  })  : _sync = sync,
        _account = account,
        super(const GuestMigrationState()) {
    _changes = _sync.store.changes.listen((_) => refresh());
    refresh();
  }

  bool _isLive(String uid) => mounted && _account()?.uid == uid;

  /// True while [uid] is still the signed-in account.
  bool isLive(String uid) => _isLive(uid);

  void _clear() {
    if (mounted) state = const GuestMigrationState();
  }

  Future<void> refresh() async {
    final account = _account();
    // Never keep showing another account's state while loading.
    if (account == null || state.account?.uid != account.uid) _clear();
    if (account == null) return;
    try {
      final unassigned = await _sync.store.unassigned();
      if (!_isLive(account.uid)) return;
      final pending = await _sync.store.ownedBy(account.uid);
      if (!_isLive(account.uid)) return;
      state = GuestMigrationState(
        account: account,
        unassignedIds: unassigned.map((t) => t.id).toSet(),
        pendingCount: pending.length,
      );
    } catch (e) {
      debugPrint('GuestMigration: Error reading local tasks - $e');
      _clear();
    }
  }

  /// The prompt owed for the last sign-in, or null. Consumes it.
  Future<GuestSyncOffer?> takeLoginPrompt() async {
    final uid = _account()?.uid;
    if (uid == null) return null;
    try {
      if (!await _sync.consumePrompt(uid) || !_isLive(uid)) return null;
      await refresh();
    } catch (e) {
      debugPrint('GuestMigration: Sync prompt unavailable - $e');
      return null;
    }
    if (!_isLive(uid) || state.account?.uid != uid) return null;
    return state.unassignedIds.isEmpty ? null : state.offer;
  }

  /// "Sync now" / "Sync tasks". True only on confirmed success, false when the
  /// tasks stay on-device, null when the offer no longer applies.
  Future<bool?> accept(GuestSyncOffer offer) async {
    final uid = offer.account.uid;
    if (!_isLive(uid)) return null;
    bool? done;
    try {
      done = await _sync.accept(uid, offer.taskIds);
    } catch (e) {
      debugPrint('GuestMigration: Sync not started - $e');
      done = false;
    }
    if (!_isLive(uid)) return null;
    await refresh();
    return _isLive(uid) ? done : null;
  }

  /// Retries uploads the current account already accepted.
  Future<void> resume({bool reconnected = false}) async {
    final uid = _account()?.uid;
    if (uid == null) return;
    try {
      if ((await _sync.store.ownedBy(uid)).isEmpty || !_isLive(uid)) return;
      await _sync.sync(uid, reconnected: reconnected);
      await refresh();
    } catch (e) {
      debugPrint('GuestMigration: Resume failed - $e');
    }
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }
}

GuestSyncAccount? _firebaseAccount() {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return null;
  return (
    uid: user.uid,
    label: guestSyncAccountLabel(
        uid: user.uid, email: user.email, phone: user.phoneNumber),
  );
}

/// What the provider needs from Firebase (replaced in tests).
final guestSyncEnvironmentProvider = Provider<
    ({
      GuestTaskSync sync,
      GuestSyncAccount? Function() account,
      Stream<Object?> authChanges,
    })>((ref) {
  // FirebaseAuth directly: importing the auth provider would pull the OAuth
  // config into every test of this file.
  return (
    sync: GuestTaskSync(
      store: GuestTaskStore.instance,
      remote: FirestoreGuestTaskRemote(),
      currentUid: () => FirebaseAuth.instance.currentUser?.uid,
    ),
    account: _firebaseAccount,
    authChanges: FirebaseAuth.instance.authStateChanges(),
  );
});

final guestMigrationProvider =
    StateNotifierProvider<GuestMigrationNotifier, GuestMigrationState>((ref) {
  final environment = ref.watch(guestSyncEnvironmentProvider);
  final notifier = GuestMigrationNotifier(
    sync: environment.sync,
    account: environment.account,
  );
  final auth = environment.authChanges.listen((_) => notifier.refresh());
  ref.onDispose(auth.cancel);
  ref.listen<ConnectivityStatus>(connectivityProvider, (previous, next) {
    if (next == ConnectivityStatus.online && previous != next) {
      notifier.resume(reconnected: true);
    }
  });
  return notifier;
});
