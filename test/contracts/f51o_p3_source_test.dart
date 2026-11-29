import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Source-text test for F51o phase P3 (docs/designs/fix-f51o.md): the tasks
/// widgets must not show yesterday's list after midnight.
void main() {
  const dir = 'android/app/src/main/kotlin/com/aura/hala';
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');
  String kt(String file) => read('$dir/$file');
  int count(String s, String needle) => needle.allMatches(s).length;

  test('T1: the updateTasksWidget handler stores saved_date natively', () {
    final s = kt('MainActivity.kt');
    final handler = s.indexOf('"updateTasksWidget" ->');
    expect(handler, isNot(-1));
    final end = s.indexOf('updateTasksWidget()', handler);
    final body = s.substring(handler, end);
    expect(
        body, contains('editor.putString("saved_date", tasksWidgetToday())'));
    expect(body.indexOf('saved_date'), lessThan(body.indexOf('editor.apply()')),
        reason: 'saved_date must be written before apply()');
  });

  test('T2: the date is local, English-digit yyyy-MM-dd', () {
    final s = kt('TasksWidget.kt');
    expect(
      s,
      contains('SimpleDateFormat("yyyy-MM-dd", Locale.ENGLISH).format(Date())'),
    );
  });

  test('T3: both widgets read counts as 0 when the snapshot is stale', () {
    final s = kt('TasksWidget.kt');
    expect(count(s, 'val stale = isTasksSnapshotStale(prefs)'), 2,
        reason: 'TasksWidget and NextTaskWidget');
    expect(
        count(s,
            'val taskCount = if (stale) 0 else prefs.getInt("task_count", 0)'),
        2);
    expect(
        count(s,
            'val tasksDone = if (stale) 0 else prefs.getInt("tasks_done", 0)'),
        2);
    expect(
        count(s,
            'val tasksTotal = if (stale) 0 else prefs.getInt("tasks_total", 0)'),
        2);
    expect(s, isNot(contains('val taskCount = prefs.getInt("task_count", 0)')),
        reason: 'no widget may read the count without the stale check');
  });

  test('T4: a snapshot without saved_date counts as current', () {
    final s = kt('TasksWidget.kt');
    expect(s, contains('prefs.getString("saved_date", null) ?: return false'));
    expect(s, contains('return saved != tasksWidgetToday()'));
  });

  test('T5: aura_tasks_widget is only written by updateTasksWidget', () {
    // saved_date is added in one place; any other writer would bypass it.
    final s = kt('MainActivity.kt');
    expect(count(s, 'getSharedPreferences("aura_tasks_widget"'), 1);
  });

  test('T6: the prefs contract documents saved_date', () {
    final c = read('.project-docs/contracts/prefs-keys.md');
    expect(c, contains('`saved_date`'));
    expect(c, contains('F51o P3'));
  });
}
