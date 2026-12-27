import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:aura_app/core/models/task.dart';
import 'package:aura_app/core/providers/connectivity_provider.dart';
import 'package:aura_app/core/providers/guest_migration_provider.dart';
import 'package:aura_app/core/services/guest_task_store.dart';
import 'package:aura_app/core/services/guest_task_sync.dart';
import 'package:aura_app/features/main/guest_sync_prompt.dart';
import 'package:aura_app/features/profile/guest_sync_card.dart';

/// Like Firestore: a timed-out write stays queued on the device until the
/// server acknowledges or rejects it.
class _Remote implements GuestTaskRemote {
  /// '$uid/$id' -> server copy.
  final docs = <String, Task>{};
  final queued = <String, Task>{};
  final sent = <String>[];
  var offline = false;

  /// The next write commits but its answer is lost.
  var loseAnswer = false;

  /// The next write is queued on the device and times out.
  var queueNext = false;

  /// Ids whose write always fails (not a connectivity error).
  final broken = <String>{};
  Future<void> Function(String id)? duringWrite;

  int get writes => sent.length;

  void _check() {
    if (offline) throw TimeoutException('offline');
  }

  @override
  Future<RemoteCopy> lookUp(String uid, String id) async {
    _check();
    final key = '$uid/$id';
    final pending = queued.containsKey(key);
    return remoteCopyOf(
      exists: pending || docs.containsKey(key),
      isFromCache: false,
      hasPendingWrites: pending,
    );
  }

  @override
  Future<void> write(String uid, Task task) async {
    _check();
    sent.add(task.id);
    if (broken.contains(task.id)) throw Exception('rejected');
    final key = '$uid/${task.id}';
    if (queueNext) {
      queueNext = false;
      queued[key] = task;
      throw TimeoutException('not acknowledged');
    }
    queued.remove(key);
    docs[key] = task;
    await duringWrite?.call(task.id);
    if (loseAnswer) {
      loseAnswer = false;
      throw TimeoutException('lost');
    }
  }

  @override
  Future<void> delete(String uid, String id) async {
    _check();
    docs.remove('$uid/$id');
  }
}

/// SharedPreferences whose disk writes can be made to fail.
class _Disk extends SharedPreferencesStorePlatform {
  _Disk(Map<String, Object> initial)
      : data = {
          for (final e in initial.entries) 'flutter.${e.key}': e.value,
        };

  final Map<String, Object> data;
  var failing = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failing) return false;
    data[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (failing) return false;
    data.remove(key);
    return true;
  }

  @override
  Future<bool> clear() async {
    data.clear();
    return true;
  }

  @override
  Future<Map<String, Object>> getAll() async => Map.of(data);
}

class _Connectivity extends ConnectivityNotifier {
  void set(ConnectivityStatus status) => state = status;
}

Task _task(String id, {String? title}) =>
    Task(id: id, title: title ?? 'title $id', createdAt: DateTime(2026, 1, 1));

Map<String, dynamic> _strings(String lang) =>
    jsonDecode(File('assets/translations/$lang.json').readAsStringSync());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Remote remote;
  late GuestTaskStore store;
  late GuestTaskSync sync;
  GuestSyncAccount? signedIn;

  const a = (uid: 'a', label: 'a@x.com');
  const b = (uid: 'b', label: 'b@x.com');

  /// A fresh store/sync/notifier over the same prefs = an app restart.
  GuestMigrationNotifier start() {
    store = GuestTaskStore();
    sync = GuestTaskSync(
        store: store, remote: remote, currentUid: () => signedIn?.uid);
    return GuestMigrationNotifier(sync: sync, account: () => signedIn);
  }

  Future<void> signIn(GuestSyncAccount account) async {
    signedIn = account;
    await GuestTaskSync.noteSignIn(account.uid);
  }

  Future<List<String>> guestIds() async =>
      (await store.unassigned()).map((t) => t.id).toList();

  Future<String?> pref(String key) async =>
      (await SharedPreferences.getInstance()).getString(key);

  final twoTasks = jsonEncode([_task('1').toJson(), _task('2').toJson()]);

  /// Prefs backed by a disk whose writes can fail.
  _Disk useDisk(Map<String, Object> initial) {
    SharedPreferences.setMockInitialValues({});
    final disk = _Disk(initial);
    SharedPreferencesStorePlatform.instance = disk;
    return disk;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({'guest_tasks': twoTasks});
    remote = _Remote();
    signedIn = null;
  });

  group('prompt', () {
    test('no eligible tasks: no prompt, nothing pending', () async {
      SharedPreferences.setMockInitialValues({});
      final n = start();
      await signIn(a);
      expect(await n.takeLoginPrompt(), isNull);
      expect(n.state.isPending, isFalse);
    });

    test('once per sign-in, also across a restart', () async {
      var n = start();
      await signIn(a);
      final offer = await n.takeLoginPrompt();
      expect(offer!.taskIds, {'1', '2'});
      expect(offer.account, a);
      expect(await n.takeLoginPrompt(), isNull);

      n = start();
      expect(await n.takeLoginPrompt(), isNull);
      await n.refresh();
      expect(n.state.isPending, isTrue, reason: 'Profile keeps the action');

      await signIn(a);
      expect(await n.takeLoginPrompt(), isNotNull);
    });

    test('a restored session (no sign-in) is not prompted', () async {
      final n = start();
      signedIn = a;
      expect(await n.takeLoginPrompt(), isNull);
      expect(remote.writes, 0);
    });

    test('old offer flag: asked once, nothing uploaded', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(GuestTaskSync.legacyPendingKey, 'a');
      final n = start();
      signedIn = a;
      await n.resume();
      expect(remote.writes, 0);
      expect(await n.takeLoginPrompt(), isNotNull);
      expect(await n.takeLoginPrompt(), isNull);
      expect(await pref(GuestTaskSync.legacyPendingKey), isNull);
    });

    test('a failed prompt-flag write does not throw into sign-in', () async {
      useDisk({'guest_tasks': twoTasks}).failing = true;
      await expectLater(GuestTaskSync.noteSignIn('a'), completes);
    });
  });

  group('account boundaries', () {
    test('switching account never exposes the previous state', () async {
      final n = start();
      signedIn = a;
      await n.refresh();
      expect(n.state.account, a);

      signedIn = b;
      final refreshing = n.refresh();
      expect(n.state.account, isNull, reason: 'cleared before loading');
      await refreshing;
      expect(n.state.account, b);

      signedIn = null;
      await n.refresh();
      expect(n.state.isPending, isFalse);
    });

    test('a failed refresh shows nothing rather than old data', () async {
      final n = start();
      signedIn = a;
      await n.refresh();
      expect(n.state.isPending, isTrue);
      await (await SharedPreferences.getInstance())
          .setString('guest_tasks', 'broken');
      await n.refresh();
      expect(n.state.isPending, isFalse);
    });

    test('account changes while the prompt is being prepared', () async {
      final n = start();
      await signIn(a);
      final offer = n.takeLoginPrompt();
      signedIn = b;
      expect(await offer, isNull);
    });

    test('account changed before accepting: nothing claimed', () async {
      final n = start();
      await signIn(a);
      final offer = await n.takeLoginPrompt();
      signedIn = b;
      expect(await n.accept(offer!), isNull);
      expect(await guestIds(), ['1', '2']);
      expect(remote.writes, 0);
    });

    test('account changed during the upload: stops, no result', () async {
      final n = start();
      await signIn(a);
      remote.duringWrite = (_) async => signedIn = b;
      expect(await n.accept((await n.takeLoginPrompt())!), isNull);
      expect(remote.writes, 1);
      expect((await store.ownedBy('a')).length, 1);
    });

    test('a stale offer is not a success', () async {
      final n = start();
      await signIn(a);
      final old = (await n.takeLoginPrompt())!;
      await signIn(b);
      expect(await n.accept((await n.takeLoginPrompt())!), isTrue);
      await signIn(a);
      expect(await n.accept(old), isNull);
      expect(remote.docs.keys, unorderedEquals(['b/1', 'b/2']));
    });

    test('labels are unique identities', () {
      expect(guestSyncAccountLabel(uid: 'u', email: 'e@x', phone: '1'), 'e@x');
      expect(guestSyncAccountLabel(uid: 'u', email: '', phone: '+20'), '+20');
      expect(guestSyncAccountLabel(uid: 'u'), 'u');
    });
  });

  group('choice and upload', () {
    test('A defers, B accepts', () async {
      final n = start();
      await signIn(a);
      await n.takeLoginPrompt(); // Later: nothing else happens
      expect(await guestIds(), ['1', '2']);

      await signIn(b);
      final offer = await n.takeLoginPrompt();
      expect(await n.accept(offer!), isTrue);
      expect(remote.docs.keys, unorderedEquals(['b/1', 'b/2']));
      expect(await pref('guest_tasks'), isNull);
      expect(n.state.isPending, isFalse);
    });

    test('A accepts and fails, then B and guests never get the tasks',
        () async {
      final n = start();
      remote.offline = true;
      await signIn(a);
      expect(await n.accept((await n.takeLoginPrompt())!), isFalse);
      expect(n.state.pendingCount, 2);
      expect(await guestIds(), isEmpty);
      await store.replaceUnassigned([_task('3')]);

      remote.offline = false;
      await signIn(b);
      await n.resume();
      final offer = await n.takeLoginPrompt();
      expect(offer!.taskIds, {'3'});
      expect(await n.accept(offer), isTrue);
      expect(remote.docs.keys, ['b/3']);
      expect((await store.ownedBy('a')).length, 2);
    });

    test('tasks added after the prompt are not part of the batch', () async {
      final n = start();
      await signIn(a);
      final offer = await n.takeLoginPrompt();
      await store.replaceUnassigned([_task('1'), _task('2'), _task('3')]);
      expect(await n.accept(offer!), isTrue);
      expect(await guestIds(), ['3']);
    });

    test('lost answer, restart, retry: no repeated write', () async {
      var n = start();
      await signIn(a);
      remote.loseAnswer = true;
      expect(await n.accept((await n.takeLoginPrompt())!), isFalse);

      n = start();
      await n.resume();
      expect(remote.sent, ['1', '2']);
      expect(remote.docs.length, 2);
      expect(await pref('guest_tasks'), isNull);
    });

    test('an unacknowledged write is never confirmed; rejection resends',
        () async {
      final n = start();
      await signIn(a);
      remote.queueNext = true;
      expect(await n.accept((await n.takeLoginPrompt())!), isFalse);

      // The queued write is visible locally but not acknowledged.
      await n.resume();
      expect((await store.ownedBy('a')).map((e) => e.task.id), ['1']);
      expect(remote.sent, ['1', '2']);
      expect(remote.docs.keys, ['a/2']);

      remote.queued.clear(); // the server rejects it
      await n.resume();
      expect(await store.ownedBy('a'), isEmpty);
      expect(remote.docs.keys, unorderedEquals(['a/1', 'a/2']));
    });

    test('cache or pending metadata is not confirmation', () {
      for (final (cache, pending) in [(true, false), (false, true)]) {
        expect(
          remoteCopyOf(
              exists: true, isFromCache: cache, hasPendingWrites: pending),
          RemoteCopy.unconfirmed,
        );
      }
    });

    test('going offline stops the pass at the first timeout', () async {
      final n = start();
      await signIn(a);
      remote.queueNext = true;
      expect(await n.accept((await n.takeLoginPrompt())!), isFalse);
      expect(remote.sent, ['1']);
    });

    test('concurrent taps share one upload', () async {
      final n = start();
      await signIn(a);
      final offer = (await n.takeLoginPrompt())!;
      final results = await Future.wait([n.accept(offer), n.accept(offer)]);
      expect(results, [true, true]);
      expect(remote.writes, 2);
    });

    test('a reconnect during a failing run adds one fresh pass', () async {
      start();
      signedIn = a;
      await store.claim('a', {'1', '2'}, () => true);
      remote.broken.add('1');
      final gate = Completer<void>();
      final secondStarted = Completer<void>();
      remote.duringWrite = (id) async {
        if (id == '2' && !secondStarted.isCompleted) {
          secondStarted.complete();
          await gate.future;
        }
      };
      final run = sync.sync('a');
      await secondStarted.future; // item 1 has already failed
      remote.broken.clear();
      final joined = sync.sync('a', reconnected: true);
      sync.sync('a', reconnected: true);
      gate.complete();
      expect(await run, isTrue);
      expect(await joined, isTrue);
      expect(remote.sent, ['1', '2', '1']);
    });

    test('a reconnect does not loop on a permanent failure', () async {
      start();
      signedIn = a;
      await store.claim('a', {'1'}, () => true);
      remote.broken.add('1');
      final run = sync.sync('a');
      sync.sync('a', reconnected: true);
      expect(await run, isFalse);
      expect(remote.sent, ['1', '1']);
    });

    test('a task edited while being sent is sent again', () async {
      final n = start();
      await signIn(a);
      remote.duringWrite = (_) async {
        remote.duringWrite = null;
        await store.updateOwned('a', '1', (t) => t.copyWith(title: 'edited'));
      };
      expect(await n.accept((await n.takeLoginPrompt())!), isTrue);
      expect(remote.docs['a/1']!.title, 'edited');
    });

    test('deleted after a lost answer: the remote copy is removed', () async {
      final n = start();
      await signIn(a);
      remote.loseAnswer = true;
      await n.accept((await n.takeLoginPrompt())!);
      await store.deleteOwned('a', '1');
      await n.resume();
      expect(remote.docs.keys, isNot(contains('a/1')));
      expect(await store.ownedBy('a'), isEmpty);
    });
  });

  group('pending task operations', () {
    test('read, edit, delete only by the owner; edits compose', () async {
      start();
      await store.claim('a', {'1'}, () => true);
      expect(await store.ownedBy('b'), isEmpty);
      expect(await store.updateOwned('b', '1', (t) => t), isNull);
      expect(await store.deleteOwned('b', '1'), isFalse);

      await Future.wait([
        store.updateOwned('a', '1', (t) => t.copyWith(title: 'edited')),
        store.updateOwned('a', '1', (t) => t.copyWith(manualOrder: 5)),
      ]);
      final edited = (await store.ownedBy('a')).single.task;
      expect((edited.title, edited.manualOrder), ('edited', 5));

      expect(await store.deleteOwned('a', '1'), isTrue);
      expect(await store.ownedBy('a'), isEmpty);
    });

    test('a stale guest save cannot take a claimed task back', () async {
      start();
      await store.claim('a', {'1'}, () => true);
      await store.replaceUnassigned([_task('1'), _task('2')]);
      expect(await guestIds(), ['2']);
      expect((await store.ownedBy('a')).single.task.id, '1');
    });
  });

  group('durability', () {
    test('one malformed record: later writes fail and change nothing',
        () async {
      final raw = jsonEncode([
        LocalTaskEntry(_task('1'), owner: 'a').toJson(),
        {'id': 'bad', 'createdAt': 'not a date'},
      ]);
      SharedPreferences.setMockInitialValues({'guest_tasks': raw});
      start();
      await expectLater(
          store.replaceUnassigned([_task('9')]), throwsA(anything));
      await expectLater(store.claim('b', {'9'}, () => true), throwsA(anything));
      expect(await pref('guest_tasks'), raw);
    });

    test('a failed claim leaves no ownership and uploads nothing', () async {
      final disk = useDisk({'guest_tasks': twoTasks});
      final n = start();
      await signIn(a);
      final offer = (await n.takeLoginPrompt())!;
      disk.failing = true;
      expect(await n.accept(offer), isFalse);
      await n.resume();
      expect(remote.writes, 0);
      // Fails closed while the disk cannot be trusted.
      await expectLater(store.ownedBy('a'), throwsA(anything));

      disk.failing = false;
      expect(await store.ownedBy('a'), isEmpty);
      expect(await guestIds(), ['1', '2']);
      expect(disk.data['flutter.guest_tasks'], twoTasks);
    });
  });

  group('account view', () {
    test('local copy wins, tombstone hides the remote copy', () {
      final merged = mergePendingTasks(
        [_task('1'), _task('2'), _task('9')],
        [
          LocalTaskEntry(_task('1', title: 'local'), owner: 'a'),
          LocalTaskEntry(_task('2'), owner: 'a', deleted: true),
        ],
      );
      expect(merged.map((t) => t.title), unorderedEquals(['local', 'title 9']));
    });

    test('pending tasks stay when the remote stream fails', () async {
      final source = StreamController<List<Task>>();
      var pending = [LocalTaskEntry(_task('1'), owner: 'a')];
      final changes = StreamController<void>();
      final events = <List<String>>[];
      final errors = <Object>[];
      final sub = overlayPendingTasks(
        source.stream,
        changes: changes.stream,
        pending: () async => pending,
      ).listen((t) => events.add([for (final x in t) x.id]),
          onError: errors.add);

      await pumpEventQueue();
      expect(events, [
        ['1']
      ]);
      source.addError(Exception('offline'));
      await pumpEventQueue();
      expect(events.last, ['1']);
      expect(errors, isEmpty);

      // With nothing pending the error is passed on as before.
      pending = [];
      source.addError(Exception('offline'));
      await pumpEventQueue();
      expect(errors, hasLength(1));
      await sub.cancel();
    });

    test('a confirmed upload does not drop from a polled remote', () async {
      start();
      signedIn = a;
      await store.claim('a', {'1', '2'}, () => true);
      final source = StreamController<List<Task>>();
      final events = <Set<String>>[];
      final sub = overlayPendingTasks(
        source.stream,
        changes: store.changes,
        pending: () => store.ownedBy('a'),
        wasConfirmed: (id) => store.wasConfirmed('a', id),
      ).listen((t) => events.add({for (final x in t) x.id}));

      source.add([]); // polled before the upload, and not polled again
      await pumpEventQueue();
      await sync.sync('a');
      await pumpEventQueue();
      expect(events, everyElement({'1', '2'}));
      await sub.cancel();
    });
  });

  group('reconnect', () {
    test('offline -> online retries through the provider', () async {
      start();
      signedIn = a;
      await store.claim('a', {'1'}, () => true);
      final connectivity = _Connectivity();
      final container = ProviderContainer(overrides: [
        guestSyncEnvironmentProvider.overrideWithValue((
          sync: sync,
          account: () => signedIn,
          authChanges: const Stream.empty(),
        )),
        connectivityProvider.overrideWith((ref) => connectivity),
      ]);
      addTearDown(container.dispose);
      container.read(guestMigrationProvider);
      await pumpEventQueue();
      expect(remote.writes, 0);

      connectivity.set(ConnectivityStatus.offline);
      connectivity.set(ConnectivityStatus.online);
      await pumpEventQueue();
      expect(remote.docs.keys, ['a/1']);
    });
  });

  group('screens', () {
    for (final lang in ['en', 'ar']) {
      final t = _strings(lang);
      final action = t['guest_sync_profile_btn'] as String;
      String filled(String key) => (t[key] as String).replaceAll('%s', action);

      Future<void> pump(WidgetTester tester, Widget home,
          {List<Override> overrides = const []}) async {
        Localization.load(Locale(lang), translations: Translations(t));
        await tester.pumpWidget(ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            locale: Locale(lang),
            supportedLocales: const [Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(body: home),
          ),
        ));
        await tester.pumpAndSettle();
      }

      Future<void> pumpPrompt(
          WidgetTester tester, Future<bool?> Function() accept) async {
        await pump(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showGuestSyncPrompt(context,
                  offer: (account: a, taskIds: {'1', '2'}),
                  accept: (_) => accept()),
              child: const Text('open'),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      testWidgets('$lang: Later shows the Profile hint only', (tester) async {
        var accepted = false;
        await pumpPrompt(tester, () async => accepted = true);
        expect(find.textContaining('a@x.com'), findsOneWidget);
        expect(find.textContaining(lang == 'ar' ? '٢' : '2'), findsOneWidget);
        await tester.tap(find.text(t['guest_sync_later'] as String));
        await tester.pumpAndSettle();
        final hint = filled('guest_sync_profile_note');
        expect(hint, contains(t['profile'] as String));
        expect(find.text(hint), findsOneWidget);
        expect(accepted, isFalse);
      });

      testWidgets('$lang: failure shows no success message', (tester) async {
        await pumpPrompt(tester, () async => false);
        await tester.tap(find.text(t['guest_sync_now'] as String));
        await tester.pumpAndSettle();
        expect(find.text(t['guest_sync_success'] as String), findsNothing);
        expect(find.text(filled('guest_sync_pending')), findsOneWidget);
      });

      for (final fails in [false, true]) {
        testWidgets(
            '$lang: Profile action uploads to the shown account '
            '(fails: $fails)', (tester) async {
          SharedPreferences.setMockInitialValues({'guest_tasks': twoTasks});
          start();
          signedIn = a;
          remote.offline = fails;
          await pump(tester, const GuestSyncCard(), overrides: [
            guestSyncEnvironmentProvider.overrideWithValue((
              sync: sync,
              account: () => signedIn,
              authChanges: const Stream.empty(),
            )),
            connectivityProvider.overrideWith((ref) => _Connectivity()),
          ]);
          expect(find.textContaining('a@x.com'), findsOneWidget);
          await tester.tap(find.text(action));
          await tester.pumpAndSettle();
          expect(find.text(t['guest_sync_success'] as String),
              fails ? findsNothing : findsOneWidget);
          expect(remote.docs.keys,
              fails ? isEmpty : unorderedEquals(['a/1', 'a/2']));
          // The action stays available until the tasks are synced.
          expect(find.text(action), fails ? findsOneWidget : findsNothing);
        });
      }
    }

    test('every guest_sync key has both locales with the same placeholders',
        () {
      final en = _strings('en'), ar = _strings('ar');
      final keys = en.keys.where((k) => k.startsWith('guest_sync_')).toSet();
      expect(ar.keys.where((k) => k.startsWith('guest_sync_')).toSet(), keys);
      for (final k in keys) {
        for (final p in ['%d', '%s']) {
          expect('${ar[k]}'.contains(p), '${en[k]}'.contains(p), reason: k);
        }
      }
    });
  });
}
