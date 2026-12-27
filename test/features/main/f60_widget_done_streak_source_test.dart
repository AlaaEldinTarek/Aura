// F60 P1: widget / notification Done reads the open tasks once, not through the cold allTasksProvider stream.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String wrapper;
  late String service;

  setUpAll(() {
    wrapper = File('lib/features/main/main_wrapper_screen.dart')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    service = File('lib/core/services/task_service.dart')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
  });

  String handleWidgetIntent() {
    final start = wrapper.indexOf('Future<void> _handleWidgetIntent()');
    expect(start, greaterThan(-1));
    return wrapper.substring(start, wrapper.indexOf('// Handle quick-add', start));
  }

  test('T1: the streak decision uses the one-shot read, not the stream future', () {
    final body = handleWidgetIntent();
    expect(body, contains('TaskService.instance'));
    expect(body, contains('.getIncompleteTasks(userId)'));
    expect(body, isNot(contains('allTasksProvider.future')));
  });

  test('T2: the 3 s guard and the unknown-list fallback stay', () {
    final body = handleWidgetIntent();
    expect(body, contains('.timeout(const Duration(seconds: 3))'));
    expect(body, contains('streak unchanged'));
  });

  test('T3: the read happens before the tasks are completed', () {
    final body = handleWidgetIntent();
    expect(body.indexOf('.getIncompleteTasks(userId)'),
        lessThan(body.indexOf('toggleTaskCompletion')));
  });

  test('T4: TaskService exposes getIncompleteTasks over the private read', () {
    expect(service,
        contains('Future<List<Task>> getIncompleteTasks(String userId) => _getIncompleteTasks(userId);'));
  });
}
