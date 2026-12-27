import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:aura_app/core/models/task.dart';
import 'package:aura_app/core/services/guest_task_store.dart';
import 'package:aura_app/core/services/task_service.dart';

/// SharedPreferences whose disk writes can be made to fail.
class _Disk extends SharedPreferencesStorePlatform {
  _Disk(this.data);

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
  Future<bool> clear() async => true;

  @override
  Future<Map<String, Object>> getAll() async => Map.of(data);
}

/// TaskService on-device paths. Firebase is not initialised, so any remote call
/// made here would fail the expectation.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Task task(String id) =>
      Task(id: id, title: 'title $id', createdAt: DateTime(2026, 1, 1));

  final service = TaskService.instance;
  final store = GuestTaskStore.instance;
  late _Disk disk;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    disk = _Disk({
      'flutter.guest_tasks':
          jsonEncode([task('mine').toJson(), task('guest').toJson()]),
    });
    SharedPreferencesStorePlatform.instance = disk;
  });

  Future<List<String>> titles(String userId) async =>
      [for (final t in await service.getTasksOnce(userId: userId)) t.title];

  // One scenario in order: TaskService and its store are singletons.
  test('claimed tasks: read, edit, reorder and delete by the owner only',
      () async {
    expect(await titles('guest_user'), ['title mine', 'title guest']);
    await store.claim('a', {'mine'}, () => true);

    expect(await titles('guest_user'), ['title guest']);
    expect(await titles('a'), ['title mine']);
    expect(await titles('b'), isEmpty);

    expect(
        await service.updateTask(userId: 'a', taskId: 'mine', title: 'edited'),
        isTrue);
    await service.updateTaskOrders(userId: 'a', tasks: [task('mine')]);
    final entry = (await store.ownedBy('a')).single;
    expect(entry.task.title, 'edited');
    expect(entry.revision, 2);

    expect(await service.updateTask(userId: 'b', taskId: 'mine', title: 'x'),
        isFalse);
    expect(await service.deleteTask(userId: 'b', taskId: 'mine'), isFalse);
    expect(await titles('a'), ['edited']);

    expect(await service.deleteTask(userId: 'a', taskId: 'mine'), isTrue);
    expect(await store.ownedBy('a'), isEmpty);
  });

  test('a guest write that is not saved is reported and not shown', () async {
    final before = await titles('guest_user');
    expect(before, contains('title guest'));
    disk.failing = true;
    addTearDown(() => disk.failing = false);
    expect(
        await service.updateTask(
            userId: 'guest_user', taskId: 'guest', title: 'lost'),
        isFalse);
    expect(await service.deleteTask(userId: 'guest_user', taskId: 'guest'),
        isFalse);

    disk.failing = false;
    expect(await titles('guest_user'), before);
  });
}
